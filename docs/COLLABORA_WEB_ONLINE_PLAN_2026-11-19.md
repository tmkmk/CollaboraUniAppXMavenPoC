# Collabora Web 在线编辑完整实施方案

日期：2026-11-19。

状态：设计交付，尚未实施、部署或进行 Web 方案真机验收。现有 Android/iOS 原生版的验收不能替代本方案验收。本文件新增独立在线方案，不修改当前业务代码、原件、原生插件或既有服务器。

## 1. 目标与结论

将 Collabora 文档引擎、字体及编辑网页部署在自有服务器，uni-app/uni-app x 通过内置 WebView 使用，业务保留一个三参数 Promise 编辑方法。APP 不再需要为在线编辑携带大型 Collabora AAR/XCFramework，也不需要首次下载本地原生引擎。

主要目标：

1. 支持 `.doc`、`.docx` 的查看、编辑、记录修订及作者。
2. Android/iOS 共用服务器编辑服务，两种 uni 宿主分别适配与验收。
3. 原件只读导入；每次编辑创建独立副本，不隐式覆盖原件。
4. 未修改返回空字符串；修改且保存成功后返回可供 `uni.uploadFile` 使用的本地文件路径。
5. 日常编辑器、字体和网页升级集中在服务器完成，尽量避免重新打基座。
6. 服务器、网页资源和通信均可自有域名部署，不依赖 Google Play 或公共 CDN。

代价：必须联网；文件需要进入服务端；服务器承担文档排版、会话内存与网络成本。此方案不提供离线编辑，也不保证网络中断后尚未发送的输入可恢复。

**不是把现有移动端 HTML/JS 上传到静态目录就能完成。** 需要 Collabora Online 服务和 WOPI 文件接口。现有 `/appsource/` 是原生资源下载目录，应保留，不能将其直接作为编辑器后端。

## 2. 已核对的项目上下文

- PoC：`D:\Code\CollaboraUniAppXMavenPoC`。
- 业务项目：`D:\Code\mdy-app`。
- 现有业务入口：`mdy-app/utils/collabora-editor.ts`，当前包含 Android 原生依赖、地址转换和初始化逻辑；不能仅替换 WebView URL 后视为跨端完成。
- iOS 合同：`docs/ios/API_CONTRACT.md`；iOS 三参数入口也采用副本编辑、返回路径的语义。
- 当前 iOS 动态资源仅字体；在线方案独立部署完整服务器引擎。
- 原生和在线版本号不能混为一谈。`0.1.14` 是现有 SDK 基线，不是应直接拉取的 Collabora Online 镜像版本。

保留现有原生实现，先通过业务配置选择在线实现。在线验收完成后，再从业务依赖中移除原生引擎并本地重新打包。仅保留代码开关而未移除原生依赖，不会显著减小包体。

## 3. 总体架构

```mermaid
flowchart TD
  A[uni-app 三参数 TS 入口] --> B[地址解析与本地文件上传]
  B --> C[文档网关 创建独立会话]
  A --> D[App 内 WebView]
  D --> E[自有接入页面 editor shell]
  E <-->|PostMessage| F[Collabora iframe]
  F <-->|HTTPS / WSS| G[Collabora Online]
  G <-->|WOPI| C
  C --> H[会话数据库与不可变文件版本]
  C --> I[结果下载接口]
  I --> A
```

职责划分：

| 模块 | 职责 |
| --- | --- |
| TS 入口 | 校验参数、解析本地地址、上传、跳转、等待、下载和一次性完成 Promise |
| WebView 页面 | 生命周期、进度、重连、返回拦截、原生与网页消息适配 |
| editor shell | iframe 启动、编辑器协议握手、模式初始化、保存命令、状态转发 |
| 文档网关/WOPI Host | 鉴权、读取、锁、写入、版本、会话隔离、导出与保留期限 |
| Collabora Online | 真正的文档加载、布局、编辑和保存，字体安装在服务器 |
| 存储 | 原始导入副本、工作版本、已确认导出版本、恢复数据 |
| 反向代理 | TLS、WebSocket 转发、请求大小限制及连接超时 |

不要求引入 Nextcloud/ownCloud。建议对接已有业务后端；后端技术栈尚未核对，不预设 Spring Boot、Node 或某种数据库已存在。

首版采用“一会话、一独立工作副本、一位编辑者”。即使两个人打开同一原件，也分配不同 WOPI fileId，避免把协同编辑、不同修订作者及独立返回副本混成同一个会话。多人协作另立需求。

## 4. 对外唯一业务函数

```ts
export function editDocument(
  fileAddress: string,
  mode: 'view' | 'edit' | 'review',
  userName: string
): Promise<string>
```

函数仅三个参数。网关地址、超时、上传限制、实现选择来自应用内部配置模块，不增加第四个业务参数，也不在插件硬编码服务器地址。

规则：

- `fileAddress` 去首尾空白后不能为空。
- 非法模式抛出 `INVALID_MODE`，不静默改写。
- `review` 时作者去首尾空白后为空或不是有效字符串，降级 `edit`；作者应限制长度并拒绝控制字符。
- 作者显示名与登录身份分离：服务端用登录用户 ID 做权限控制，不能因客户端传入“管理员”而获得权限。
- 未修改、正常退出：返回 `''`。
- 修改、保存确认、下载校验成功：返回本地稳定路径。
- 初始化、下载或最终退出失败：reject 带 code/message/sessionId 的错误。
- 单次保存失败：保留页面与会话，允许重试，Promise 不提前 resolve。
- 应用进程被系统终止：原 Promise 不可能跨进程存活；下次启动通过保存的 sessionId 提供恢复入口。
- 同一宿主同时只能有一个前台编辑会话；重复调用返回 `SESSION_BUSY`，不复用另一文件的 Promise。

示例：

```ts
import { editDocument } from '@/utils/collabora-editor'

const filePath = await editDocument(address, 'review', currentUserName)
if (filePath !== '') {
  uni.uploadFile({
    url: businessUploadUrl,
    files: [{ name: 'file', uri: filePath }],
    success: handleUploadResult,
    fail: handleUploadFailure
  })
}
```

此示例表达目标合同；实际 `files` 类型与路径格式应在普通 uni-app、uni-app x、Android、iOS 四组合分别编译并真机验证。H5 不能返回手机沙箱路径，不列入本三参数路径合同。

## 5. 输入地址兼容策略

| 输入 | 首版处理 | 限制 |
| --- | --- | --- |
| HTTPS 文件 URL | 优先客户端下载到可读缓存后上传；允许受控后端导入作为优化 | 不能假设服务器与手机的登录态相同 |
| HTTP URL | 仅宿主网络策略允许时使用；优先改 HTTPS | 不关闭全局 ATS/明文限制 |
| uni 下载临时地址、`_doc/` 等 | 使用对应宿主路径 API 转换并复制/上传 | 必须用真实返回值，禁止猜路径 |
| `file://`、沙箱绝对路径 | 校验访问权限后读取副本上传 | 不需要源文件写权限 |
| Android `content://` | 在已有授权期间流式复制到应用缓存后上传 | 无授权不可绕过；不把 content URI 交给服务器 |
| iOS Files/iCloud | 使用获得授权的文件 URL，协调下载/复制后上传 | 提供者和安全作用域需单独适配；不能承诺纯 TS 覆盖所有情况 |
| FTP/FTPS/SFTP | 首版返回 `UNSUPPORTED_SCHEME` | 后续增加服务器连接器，凭据通过受控配置提供，不能放在 URL 日志里 |
| `blob:`/`data:` | 首版不接受 | 除非后续实现明确的跨容器读取协议 |

只读本地文件适合此方案：读取上传后由服务器编辑副本，结果下载到应用可写目录。文件名、扩展名、MIME、魔数和真实可打开性都需校验，不能只看 URL 后缀。

遇到需要登录 Cookie/header 的 URL，优先使用现有业务下载能力取得临时文件后调用。三参数函数不接收任意 header 集合；不要在服务端自动转发手机所有凭据。

## 6. 业务 HTTP API（拟新增，不是现有接口）

统一前缀 `/api/office/v1`，使用业务登录鉴权，sessionId 不等同授权凭据。写操作携带 `Idempotency-Key`；错误统一 `{code,message,sessionId?,requestId}`。

| 方法与地址 | 输入 | 返回/职责 |
| --- | --- | --- |
| `POST /imports` | multipart `file` | `{importId,name,size,sha256,expiresAt}`，暂存导入副本 |
| `POST /imports/from-url` | `{url}` | 可选受控导入；严格 SSRF 校验；可异步返回任务 ID |
| `POST /sessions` | `{importId,mode,userName}` | `{sessionId,effectiveMode,editorUrl,expiresAt,capabilities}` |
| `GET /sessions/{id}` | 登录态 | 状态、已保存版本、导出状态、错误；不得泄露其他用户会话 |
| `POST /sessions/{id}/commands` | `{requestId,type:'save'或'close'}` | 202 接受任务；不代表保存完成；转发到当前 shell |
| `GET /sessions/{id}/commands` | 当前编辑会话授权、cursor | shell 收取待处理命令，首版可轮询；后续可 SSE |
| `POST /sessions/{id}/events` | `{eventId,sequence,type,payload}` | 收集 shell 状态；服务端校验会话与序号；不能仅凭事件判定文件已落盘 |
| `POST /sessions/{id}/finalize` | `{requestId,saveAttemptId}` | 202，发起冻结输入、最终保存及导出流程 |
| `GET /sessions/{id}/result` | 登录态 | `pending` / `unchanged` / `ready` / `failed` |
| `GET /sessions/{id}/exports/{version}/content` | 登录态或短期下载授权 | 下载已冻结不可变版本；含长度、摘要与安全文件名 |
| `POST /sessions/{id}/ack` | `{version,sha256}` | 客户端确认已持久保存，随后允许进入清理宽限期 |
| `POST /sessions/{id}/abandon` | 显式用户放弃意图 | 保留恢复副本到期；不能由点击返回隐式调用 |

结果结构示意：

```json
{
  "state": "ready",
  "sessionId": "opaque-id",
  "modified": true,
  "export": {
    "version": 7,
    "name": "document.docx",
    "size": 12345,
    "sha256": "64位十六进制摘要",
    "downloadPath": "/api/office/v1/sessions/opaque-id/exports/7/content"
  }
}
```

`unchanged` 时 `modified=false` 且没有 export。下载必须绑定 version，不能让客户端请求“最新文件”时拿到并发变化的内容。

## 7. WOPI 文件接口

由 Collabora 服务调用，不对外复用普通上传接口。采用不可猜 fileId 与短期、限定用户/租户/文件/模式的 WOPI token。实际字段与操作依据锁定版本 SDK 和集成流量验证。

最小实现范围：

| 操作 | 路由 | 核心要求 |
| --- | --- | --- |
| CheckFileInfo | `GET /wopi/files/{fileId}` | 文件名、大小、版本、所有者、用户 ID、显示名、读写权限和 PostMessage origin |
| GetFile | `GET /wopi/files/{fileId}/contents` | 返回会话工作版本，不返回其他会话原件 |
| PutFile | `POST /wopi/files/{fileId}/contents`，Override=PUT | 验证写权限与锁，写入新版本，完成持久化再响应成功 |
| Lock/RefreshLock/Unlock/GetLock | `POST /wopi/files/{fileId}`，对应 Override | 按协议校验锁和过期；冲突返回409及实际锁信息 |
| UnlockAndRelock | 同上 | 按实际客户端要求实现锁原子替换 |
| PutRelativeFile/RenameFile | 按固定版本协议 | 首版不开放另存/重命名，能力声明和 UI 同步；需要格式转换时单独实现并验收 |

CheckFileInfo 至少明确 `BaseFileName`、`Size`、`Version`、`OwnerId`、`UserId`、`UserFriendlyName`、`UserCanWrite`、`PostMessageOrigin` 及已实现锁能力；扩展字段按版本核对。不宣称支持未实现的能力。

view 会话由服务端拒绝写入；隐藏工具栏不是权限控制。锁不匹配应按协议报错，不能用“总返回200”解决保存失败。Microsoft 的 WOPI 文档用于协议参考，不意味着本项目接入 Microsoft 365 或需要其商业合作计划。

存储顺序：校验→流式暂存→校验类型/大小/摘要→生成不可变文件对象→数据库事务提交版本指针→返回成功。跨对象存储和数据库没有天然原子事务，采用不可变对象+事务指针+孤儿对象回收；若使用本地文件则同文件系统原子 rename 并落盘。不得先返回成功再异步写实际内容。

## 8. 保存、退出与“未修改”的判定

这是首要验收门槛，不能照搬“收到 saved 消息即关闭”的简化实现。

### 8.1 会话状态

`IMPORTING → PREPARING → READY → EDITING → FINALIZING → EXPORT_READY → CLIENT_ACK → CLOSED`

错误进入可恢复 `SAVE_FAILED` 或 `DISCONNECTED`，保留工作副本。无修改路径为 `READY/EDITING → FINALIZING → UNCHANGED → CLOSED`。最后一次 `ModifiedStatus=false` 只说明当前内容相对最近保存不脏，不能说明整个会话没有修改。

### 8.2 保存关闭协议

1. 用户点对钩、返回、系统返回或业务关闭都进入同一个关闭请求，使用幂等 requestId。
2. shell 阻止新的编辑操作；正在输入法组合时等待提交，不能直接销毁 WebView。
3. 固定版本适配器确认输入消息已进入编辑器处理序列，再发送保存。仅等待若干毫秒不是可靠屏障；版本不提供可验证顺序时，需要受控服务端/Web补丁，不能宣布保存可靠。
4. 通过官方 PostMessage 的 `Action_Save` 和通知响应走保存流程；具体字段、回包与修订状态事件从锁定版本 SDK/源码核对。
5. 网关等待匹配保存流程的 WOPI 版本提交；保存响应与服务器持久版本共同确认。WOPI 请求不一定携带前端 requestId，不能假设天然可一一对应。
6. 单会话只允许一个 finalize，结合当前 generation、最终 dirty 状态和 PutFile 提交序列关联；自动保存也可能交错。若无法证明最终输入已保存，则保持会话并报告，不返回旧版本。
7. 有效编辑已经被自动保存、最终保存返回 unmodified 时，可以返回该已确认新版本，不能误报失败；前提是没有尚未确认的新输入。
8. 冻结导出版本并完成输入状态校验，服务端给出 `ready/unchanged`，客户端随后下载。
9. 下载长度/摘要校验、持久化到 exports 目录后才 resolve 路径；失败保留服务端结果供重试。
10. finally 清理计时器、网络订阅、页面监听和前台会话锁；不删除尚未被消费的输出文件。

### 8.3 未修改判定

不能只比较 DOCX 原始 ZIP 哈希，也不能只统计 PutFile 次数：加载、修订设置或格式元数据可能改变序列化结果。

首选方式：固定版本中建立模式设置完毕后的干净基线，维护用户编辑代次与已保存代次；初始化完成前不允许编辑。验证修改后保存、再撤销到已保存状态仍返回已修改文件。

必须明确覆盖：

- 打开即返回：空串。
- review 初始化开关变化但用户未编辑：空串，不自动接受/拒绝源修订。
- 编辑已保存，再次无新输入返回：返回已保存路径。
- 编辑后全部撤销回初始内容且此前没有已提交的新内容：目标返回空串；以引擎撤销/修改状态和固定版本实测确定，不能仅靠按键计数。
- 若当前协议不能区分初始化修改和用户修改，列为上线阻塞，补受控适配；不得猜测空串或成功路径。

DOCX 可以在测试中解析正文、样式、修订与作者作为证据，但不能只用“纯文本相同”判定所有格式编辑都没变化。DOC 需真实编辑器打开/导出验证。

## 9. 模式、作者与界面

| 模式 | 服务端权限 | 编辑器行为 |
| --- | --- | --- |
| view | 只读token，拒绝PutFile | 查看，无修改返回空串 |
| edit | 会话副本可写 | 普通编辑，不因前次review会话残留状态误开修订 |
| review | 副本可写、绑定用户ID和显示名 | 开启记录修订，确认状态后才允许输入 |

对已有修订文档，保留所有修订记录；显示最终内容与是否显示标记分别配置。沿用当前合同的最终内容显示策略，不能通过“接受全部修订”实现最终视图。

作者从会话 CheckFileInfo 提供，每会话独立；DOCX 实测 `w:ins`/`w:del` 中作者，DOC采用编辑器审阅结果核验。发送命令成功不代表修订模式生效。

UNO 命令通过锁定版本公开支持的 PostMessage 适配，建立允许列表；任意命令、源码私有方法不能宣称稳定API。普通编辑、只读、修订、保存、退出、插入/替换是首版边界，其余原生 API 用能力表标记支持或明确错误。

界面定制优先在 shell 实现返回、加载、错误和恢复；Collabora 工具栏定制采用支持的配置。需改内部Web代码时建立小补丁和版本回归，不让业务页面直接访问跨域iframe内部对象。

## 10. uni-app WebView 通信与生命周期

外层 shell 与 Collabora iframe 用 `window.postMessage`，严格检查 `event.origin` 和 `event.source`，发送使用精确 targetOrigin，禁止 `*` 携带令牌。

普通 uni-app、uni-app x 的 WebView 桥不是同一个实现：分别封装。普通 `@message` 的时机不能当作实时可靠通知；WebView向APP消息只作唤醒，**业务结果以网关状态为准**。

建议首版：shell与APP都通过HTTP状态/命令队列完成可靠闭环，消息桥用于进度优化。轮询示例：前台保存期间1秒，正常编辑3秒，后台暂停并恢复查询；这些是初值，需压测调整。SSE/WebSocket属于后续优化，仍需断线重连与游标去重。

路由参数只携带 sessionId 和一次性启动票据，不放长期登录token。服务端兑换票据后提供启动页，以POST表单提交WOPI token到discovery给出的editor action URL；不要硬编码带构建号的编辑器路径。

退出原则：

- 系统返回先触发关闭协议，结果未知时不直接 navigateBack。
- iOS侧滑、Android返回、网页关闭按钮均需分别验证。
- App切后台不能视为保存完成；恢复时核对会话和最后版本。
- 网页加载结束不等于编辑器ready；进度分上传、准备、连接、加载、保存、下载，未知总量显示阶段状态，不伪造百分比。
- 用户确认放弃前提示是否存在服务器已保存副本，避免误删可恢复数据。

## 11. 部署规划

### 11.1 域名与运行环境

建议独立子域：`office.<自有域名>` 用于 Collabora，`editor.<自有域名>` 用于 shell/API；也可以将shell与业务API同源。最终域名需实施时按DNS/TLS实际情况配置，不假设当前域名已有证书。

Linux服务器运行Docker/Compose或受支持的软件包部署，公网仅暴露HTTPS。Collabora内部端口、数据库、缓存和管理控制台不直接暴露。反代必须支持WSS长连接。

PoC起步预算可按独立4vCPU、8GB内存、SSD预留空间评估，此为测试起点，不是并发承诺。用代表性文件和1/5/10/20会话阶梯压测后，按CPU、RSS、打开时间、保存P95和网络测量定容量。记录每文档大小、页数、图片和修订密度。

CODE可用于开发验证；官方不推荐用于生产。生产应选择有维护支持的Collabora Online版本，并核对商业支持/许可和实际部署条款，不把开源等同无限生产支持。

### 11.2 目录与版本固定

```text
/srv/collabora-online/
  deploy/                 # compose、nginx模板与镜像锁定清单
  config/                 # 不含明文凭据的配置
  secrets/                # 限权运行时凭据，不进Git
  workspace/              # 会话临时文件，仅服务账号访问
  logs/                   # 脱敏结构化日志
  backups/                # 按策略备份，禁止当作临时目录清理
```

镜像必须锁定实际验证的tag和digest，禁止生产跟随latest。记录Collabora版本、镜像digest、shell提交、网关提交、协议适配版本、字体清单及宿主版本。

Compose结构模板（不是可立即执行的成品；网关需先实现）：

```yaml
services:
  collabora:
    image: ${COLLABORA_IMAGE:?set tested image with digest}
    restart: unless-stopped
    ports:
      - "127.0.0.1:9980:9980"
    env_file:
      - ./secrets/collabora.env
    # TLS终止、WOPI允许主机、frame ancestors、字体与沙箱参数
    # 按选定版本官方模板补全，不使用privileged绕过配置问题。
  office-gateway:
    image: ${OFFICE_GATEWAY_IMAGE:?build gateway first}
    restart: unless-stopped
    ports:
      - "127.0.0.1:18080:8080"
    env_file:
      - ./secrets/gateway.env
    volumes:
      - ./workspace:/data/workspace
```

采用主机Nginx时，上游指向回环端口；采用容器Nginx时必须使用服务名与容器网络，不能把容器内127.0.0.1当作宿主。

部署顺序：

1. 核对服务器系统/架构、磁盘、现有端口、Docker、域名与证书，备份已有配置。
2. 锁定开发镜像，按官方当前反代配置部署 `/hosting/discovery`、静态Web资源、`/cool/` HTTP和WebSocket路由；不凭过时路径猜配置。
3. 部署网关和存储，验证原子保存、鉴权和锁，再配置WOPI允许域。
4. 部署shell，按discovery解析doc/docx动作URL，验证frame/CSP与PostMessage握手。
5. 从Collabora容器验证能访问外部WOPI地址；从手机验证能访问编辑域与WSS。
6. 完成HTTPS/锁/保存故障测试后开放测试账号，再做手机验收。

阶段性命令检查：`docker compose config`、`docker compose up -d`、`curl -f https://<office>/hosting/discovery`、`nginx -t`。这些命令需在已补齐版本配置和凭据的隔离部署目录执行；discovery成功不代表文档保存通过。

### 11.3 字体与更新

字体安装在服务器引擎可访问的字体目录，固定字体清单/许可证/哈希，验证中文排版。可以复用已收集许可材料，但不能直接假设iOS字体ZIP所有内容都适用服务器版本。

升级时先新建隔离版本、跑验收矩阵、让旧会话自然结束，再切新会话。活跃文档不能只靠负载均衡随机切不同Collabora节点；多节点会话归属和共享存储必须另做设计。

Web方案没有手机原生资源初始化URL。业务配置改为文档网关入口；旧原生资源URL保留用于旧版客户端。

## 12. 数据模型与安全

建议逻辑实体（实际表名按后端现状确定，当前不执行数据库修改）：

- `office_import`：tenantId、ownerId、sourceType、safeName、objectKey、size、sha256、expiresAt。
- `office_session`：importId、userId、author、mode、state、generation、savedGeneration、version、expiry、lastError。
- `office_version`：sessionId、version、objectKey、size、sha256、committedAt；不可变。
- `office_lock`：fileId、lockId、expiry及原子刷新信息。
- `office_event/command`：sessionId、sequence/requestId、type、state；去重与审计。

只新增隔离表，迁移脚本可回滚；删除表前确认没有存活会话和保留文件。数据库备份需与对象版本一起恢复，禁止仅恢复指针不恢复文件。

安全要求与业务有关：

1. 所有读写/下载重新验证租户、用户和会话，不凭fileId或路径授权。
2. WOPI token限定文件、模式和有效期；续期机制覆盖长编辑，不在网页URL、错误或访问日志泄露长期凭据。
3. 后端URL导入限制协议、域名、端口、大小、超时；每次重定向/DNS解析重新检查目标，拒绝回环、内网、链路本地及云元数据地址。
4. 文件名不能控制落盘目录；校验DOC/OOXML类型和解压体积，拒绝密码加密或不支持文档时明确提示。
5. 限制出站连接与文档外部链接加载，按发行版安全配置运行引擎沙箱。
6. iframe允许来源、WOPI允许主机和精确PostMessage origin成套配置，不能靠关闭校验解决跨域问题。
7. 保留期限建议：未完成导入24小时、异常会话恢复72小时、已下载导出保留24小时宽限期；作为可配置初值，按业务合规要求确认后执行，不删除用户原件。
8. 日志禁止记录正文、密码、token、完整敏感URL或文件内容；保留sessionId/requestId、版本、大小、耗时及错误码。

## 13. 故障恢复与可观测性

| 故障 | 预期行为 |
| --- | --- |
| 网络断开 | 保留会话、提示未确认保存，恢复后核对版本，不返回空串冒充成功 |
| PutFile失败/磁盘满 | 失败回包，编辑器保持打开；已提交版本保留 |
| 锁冲突 | 409，明确冲突，不覆盖其他写入 |
| 结果下载失败 | 已冻结导出仍可重试，不要求用户重新编辑 |
| App被杀 | 重启后列恢复会话；不声称原Promise还在 |
| 服务重启 | 从持久存储恢复已提交版本；未到达服务端的输入不保证恢复 |
| 保存通知丢失 | 查询持久版本并匹配保存代次，不依赖单次回调 |
| 令牌过期 | 受控续期或恢复会话，不能通过关闭鉴权继续编辑 |

监控：打开成功率、ready耗时、保存P95、PutFile失败、锁冲突、断线重连、下载校验失败、活跃会话、CPU/RSS、磁盘余量与清理积压。日志按sessionId串联端到端，不在聊天中输出整份长期Logcat。

## 14. 拟修改/新增文件范围

仅实施时创建，当前没有创建以下业务文件：

```text
CollaboraUniAppXMavenPoC/web-online/
  gateway/                 # 结合已确认后端技术栈实现
  editor-shell/            # iframe接入和固定版本协议适配
  deploy/                  # 镜像、反代、字体与部署模板
  contracts/               # OpenAPI、事件和能力表
  tests/                   # WOPI、保存故障及固定文档样本
mdy-app/utils/collabora-editor.ts
mdy-app/utils/collabora-web/session.ts
mdy-app/utils/collabora-web/address.ts
mdy-app/utils/collabora-web/download.ts
mdy-app/pages/office/editor.vue
mdy-app/pages.json
```

`collabora-editor.ts`保持业务唯一三参数导出，内部选择原生/在线实现。示意路径需实施前结合现有结构确定，不能覆盖已有同名模块。uni-app x另设对应页面/UTS薄适配；不假定普通Vue文件直接可用。

不修改现有原生SDK内部行为。业务manifest/原生依赖移除只在在线通过验收后进行，需要本地重新构建时同步递增版本名和编号。

## 15. 实施阶段与进入条件

### A：环境与协议锁定

盘点现有后端、授权部署机器、DNS/TLS、存储和用户身份来源；选定镜像并记录digest。建立公开协议能力清单，确认doc/docx可编辑、移动UI、修订与保存响应支持。

交付：环境清单、固定版本、隔离compose/反代配置；尚不移除原生依赖。

### B：服务器最小闭环

实现导入、会话、WOPI文件/锁、持久版本及shell。桌面浏览器验证打开、编辑、保存、取回和原件不变；重点验证自动保存与最终保存交错。

交付：可重复脚本、样本哈希与服务器日志；不算手机通过。

### C：三参数客户端接入

先普通uni-app，后uni-app x。实现地址上传、WebView页面、退出拦截、Promise一次性完成、结果下载和错误恢复。必要的Provider薄桥只处理文件权限，不重新引入大型引擎。

### D：真机与故障验收

Android/iPhone各自完成下节矩阵，输入使用实际键盘/IME；自动WebKit输入可作为辅助，不能替代真实中文输入验收。记录版本和原件/结果SHA。

### E：精简业务包与灰度

在线矩阵通过后再移除原生Collabora依赖、资源与不再使用的配置，保留其他原生模块。本地打包测安装包大小；灰度用户开启在线路由。旧包继续使用旧服务；不要在服务切换时删除原生资源目录。

### F：生产交付

完成稳定发行选择、容量压测、监控告警、备份恢复、运维手册和回滚。后端/服务器有费用或许可采购时单独确认具体方案，不自动购买。

## 16. 验收矩阵（全部为待执行）

| 场景 | 通过标准 |
| --- | --- |
| HTTPS DOCX | 打开、头部键入秒级时间戳、保存下载、解析首段匹配、原件SHA不变 |
| DOC | 真实二进制DOC编辑保存，重新打开内容/格式正确，不以扩展名冒充 |
| 临时/只读文件 | 有读权限即可导入，返回副本可读写上传，源不变 |
| 无修改返回 | edit/view/review分别直接返回空串，无保存失败提示 |
| review作者 | 指定作者的新增/删除修订真实存在，原有修订保留 |
| 空作者review | 降级edit，事件和结果不残留上次作者 |
| view权限 | UI和直接写接口均无法写入 |
| 保存再编辑再撤销 | 最终返回已确认保存的修改，不误判空串 |
| 连续保存 | 结果含最后输入，不重复resolve，不落回旧版本 |
| 中文输入法 | 拼音候选/组合输入中保存和退出，内容不截断、不丢最后字符 |
| 上传回传 | 返回路径原样用于uni.uploadFile，服务收到文件SHA匹配 |
| 弱网/断网 | 不误报成功；已保存结果可恢复；明确未保存部分 |
| 回调重复/丢失 | 一次返回，状态查询可恢复，不关闭错误会话 |
| 系统返回/侧滑 | 与对钩同一保存关闭协议，无白屏、悬空Promise |
| 锁冲突/存储失败 | 明确错误、保留副本、重试可恢复 |
| 多用户隔离 | 猜sessionId/fileId不可访问，作者与权限不串会话 |
| 长时会话/过期 | token续期或明确恢复，静默丢失不可接受 |
| 进程结束 | 下次启动能查恢复数据，不声称Promise跨进程保留 |
| 包体对比 | 同宿主/配置移除依赖前后APK/IPA实际大小对比 |

普通uni-app Android、普通uni-app iOS、uni-app x Android、uni-app x iOS分别记录结果。任一组合未经验证，文档标未验证，不以共用服务端推断全部通过。

## 17. 交付物、成本和回滚

最终应交付：网关源码/OpenAPI、shell源码、固定镜像清单、部署/备份脚本、三参数TS与平台薄适配、测试样本及证据、安装包体积对比、操作手册、未验证事项。

成本按测试数据填写：服务器规格/并发、每会话内存、文档上传下载流量、存储保留、生产支持许可；本方案不虚构报价或宣称固定配置能支持多少用户。

回滚：在线灰度期间保留原生路由与可用旧基座；已移除原生引擎的新版APP不能仅靠远程开关恢复原生编辑，需要安装含引擎的包。因此生产切换前保留服务端上一稳定版本及数据兼容，回滚时等待或保护活跃会话。

未来通常无需打包：服务器字体、同协议内的编辑器和shell修复、网关保存逻辑。仍可能需要打包：WebView能力/系统权限变更、原生文件访问桥、平台SDK升级、首次移除大型原生依赖。不能承诺所有未来变化都免打包。

## 18. 后续执行提示词

> 阅读 `D:\Code\CollaboraUniAppXMavenPoC\docs\COLLABORA_WEB_ONLINE_PLAN_2026-11-19.md` 后实施。先核对工作树、当前原生合同和现有后端技术栈，保留原件及所有用户修改，不自动提交或推送Git。按A到F阶段推进，先建立隔离Web PoC，不覆盖现有原生服务或业务入口。锁定Collabora Online版本并实现WOPI、保存/退出确认和三参数Promise；未修改返回空串，保存确认后下载可上传副本。按真实能力处理文件地址，FTP等不支持时明确错误。以普通uni-app和uni-app x的Android/iPhone实机矩阵验证，不能将桌面测试或PostMessage发送成功当成保存成功。仅在必要时本地打包，不云打包。遇到必需登录、系统授权或商业采购时明确指出；产出源码、部署说明、证据和未验证项。

## 19. 官方资料与查证边界

本方案的接口/状态机/目录/部署初值为拟实施设计，不是官方提供的现成SDK。实施时必须重新核对所选版本。

- Collabora WOPI集成定位：[WOPI integration](https://www.collaboraonline.com/blog/wopi-is-open-your-office-stack-should-be-too/)。
- Collabora SDK与PostMessage手册：[SDK manual](https://sdk.collaboraonline.com/CO-SDK-manual.pdf)。本次网页直开遇到站点验证，搜索索引可见Action_Save与通知响应；未据此假定所有版本的参数完全一致，实施需取固定版本手册/源码逐项确认。
- 开发版与生产用途：[CODE](https://www.collaboraonline.com/code/)、[FAQ](https://www.collaboraonline.com/faqs/)。
- WOPI写入与锁协议：[PutFile](https://learn.microsoft.com/en-us/microsoft-365/cloud-storage-partner-program/rest/files/putfile)、[reference](https://learn.microsoft.com/en-us/microsoft-365/cloud-storage-partner-program/reference)。Collabora实际调用子集仍需固定版本验证。
- 普通uni-app桥接及消息时机：[web-view](https://uniapp.dcloud.net.cn/component/web-view.html)。
- uni-app x独立组件合同：[web-view](https://doc.dcloud.net.cn/uni-app-x/component/web-view.html)。

当前成果仅本方案文档。未创建后端接口、数据库表、镜像、域名或在线服务；没有Web版真机结果，不得把原生版2026-11-18的通过记录转记为本方案通过。
