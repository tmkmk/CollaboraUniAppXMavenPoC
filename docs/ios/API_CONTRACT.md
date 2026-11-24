# iOS Collabora 0.1.14 公开 API 合同（候选）

状态：2026-11-18 的 0.1.14 iOS 候选。r3 Debug/Release device-only XCFramework 已封装并逐文件校验；独立普通 uni-app 与 uni-app x 宿主均完成 HBuilderX 资源导出、真实框架链接、签名及真机编辑保存验收。最新 classic 18 验证公开 `openDocument(options)` 的完整对象参数与 HTTPS 输入、无修改空路径，以及带非空参数的 UNO 命令真实修改输出；最新 x 2.5.35 以本轮 UTS 源完成编辑、保存、返回与取回 DOCX，首段含输入 `22:06:42`，输出 SHA-256 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`，原件 SHA-256 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d` 不变。review/view/上传的已验范围见下表，未覆盖边界仍按本合同区分。逐版设备记录见 [DEVICE_ACCEPTANCE.md](DEVICE_ACCEPTANCE.md)。此源码目录不附带二进制，完整交付 ZIP 包含 r3 框架。

业务注入的 HTTPS 资源前缀当前仅用于 318 个动态字体文件。原生引擎、桥接、JS、HTML、词典和 NotoColorEmoji 随签名应用包交付，不通过该前缀远程更新。


## 入口与生命周期

业务配置层先从插件调用 `configureCollaboraResources(httpsResourceBaseUrl)`，再调用 `editDocument(fileAddress, mode, userName): Promise<string>`。资源前缀只来自业务配置，插件不内置域名。普通 uni-app 可使用 `sdk/ios/uni-plugin/utils/collabora-editor.ts` 作为仅导出三参数编辑函数的业务入口；初始化、进度与事件等低层能力仍从插件直接导入。uni-app x 可直接从同一 UTS 插件导入。两种宿主均须单独编译与运行验收。

| 参数 | 值 | 语义 |
| --- | --- | --- |
| `fileAddress` | 非空字符串 | `https://`、受 ATS 许可的 `http://`、`file://`、沙箱绝对路径或 UTSiOS 能转换的无 scheme 相对/uni 临时路径；原生层复制成可写会话副本。Files/iCloud Provider 需实际授予的 `file://` URL，由原生层访问并协调复制。 |
| `mode` | `view` / `edit` / `review` | 对应原生 `readonly` / `edit` / `revision`。`review` 且作者为空时降级 `edit`。 |
| `userName` | 字符串 | 修订作者；每次会话单独传递，不能沿用前次全局值。 |

iOS 小屏编辑器首次显示时会先处于查看阶段，即使底层文档可编辑。修订模式先通过编辑器已有的 `_switchToEditMode()` 进入可编辑视图，确认 `isEditMode()` 后才发送记录修订命令，最后核对 UNO 状态；不会把一次 JavaScript 调用成功当作修订已启用。查看模式始终保持只读。最终视图显示只发送精确的 `.uno:ShowTrackedChanges`：固定引擎 `sw/sdi/swriter.sdi` 将该槽声明为 `ReadOnlyDoc = TRUE` 和 View 组，Writer 实现仅改变红线显示。原生不会为查看模式发送 `setviewreadonly=false` 或开放任意编辑 UNO 命令。classic 已验证 review 作者、view 只读；x 已验证指定作者 review 修订与无输入空串，以及 view 的越权尝试；x 空作者 review 仍待实测。

隔离构建按顺序应用 `patch-embedded-host.py`、`patch-save-barrier.py`、`patch-readonly-session.py` 和 `patch-controller-lifecycle.py`，不修改原上游工作树。只读意图由原生 `DocumentData` 传至 WSD，会话设置 `writable=false/readOnly=true` 并在 Kit 加载时设置只读视图；仅将 Web 按钮隐藏不能作为权限保障。模式配置可能使 Writer 自身产生 modified 状态，原生保持 UI 不可交互，待输入队列与 Kit 消息屏障确认后只允许一次 `XModifiable.setModified(false)` 建立会话干净基线，再发送 ready。baseline token 的设置、验证、清理与 DocumentData 释放均受同一 mutex 保护。classic 10 已证实有作者的 review 不输入关闭返回空串，classic 10/11 和 x 2.5.27 已覆盖部分 view 越权路径；更多直接写入路径仍待设备覆盖。

`ftp://`、`ftps://`、`sftp://` 明确抛出 `UNSUPPORTED_SCHEME`。Android `content://` 无法继承到 iOS。空地址的文件选择器不属于当前三参数入口；调用方先用系统文件选择器获得真实授权的地址。`http://` 受宿主 ATS 配置约束，插件不关闭全局 ATS。

Promise 只在编辑器返回时完成一次：未修改返回 `''`；已修改且保存确认后返回应用沙箱内稳定的绝对文件路径，供 `uni.uploadFile({files:[{name:'file',uri:result}]})` 使用。低层原生 `returned.outputPath` 仍为 `file://` URL，UTS 三参数入口只对本地文件 URL 做解码和路径提取，解码错误会拒绝。输出位于应用可持久访问的 exports 目录，不能指向系统可清理的临时文件。准备输入时不会覆盖原件，包含只读来源。初始化或加载失败时拒绝 Promise；单次保存失败发事件与原生提示并保留会话供重试，最终退出仍有未保存内容或返回出错时才拒绝 Promise。未确认保存的内容应保留可恢复的会话副本。原件写回不是此入口的隐式行为。

## 与 Android 0.1.14 对齐的底层函数

| 函数 | 返回 | 约束 |
| --- | --- | --- |
| `configureCollaboraResources(baseUrl)` | `void` | 三参数业务入口的资源配置；必须 HTTPS。 |
| `initializeEngine(resourceBaseUrl)` | `Promise<void>` | 相同前缀并发调用共享初始化；资源与原生引擎就绪后才成功。 |
| `onEngineProgress(callback)` / `offEngineProgress(id)` | 监听 ID / `void` | 阶段 `download/install/load/ready/error`；未知总量不应伪造百分比。 |
| `openDocument(options)` | `void` | 需要已初始化；公开入口验证参数后自行调用原生 `prepareDocument` 建立可写会话副本，`filePath` 可使用与三参数入口相同的受支持地址。准备期间占用会话锁，失败发 `error` 事件并释放锁。`userName/mode/enableTrackChanges` 与 Android 合同对应。iOS 拒绝非空 `sourceUri`；`webOptions` 仅接受布尔 `collaboraFinalView`。classic 18 已实测从外部 JS 传完整 options 与 HTTPS 地址打开，收到 `ready`，无修改关闭返回空路径。 |
| `executeUnoCommand(command,args?,force?)` | 请求 ID | 接受 `.uno:` 命令；请求 ID 只代表已发送，完成以事件为准。iOS UTS 导出采用有默认值的非可选 `UTSJSONObject` 和 `boolean` 以适配 DCloud iOS 反射调用；调用方仍可省略后两项。 |
| `insertText(text)` / `replaceText(search,replace)` | 请求 ID | 分别发送 `.uno:InsertText` / `.uno:ExecuteSearch`（`SearchItem.Command=3`）。 |
| `saveDocument()` / `closeDocument()` | 请求 ID | 保存或保存并关闭请求；须等待 `saveCompleted` 与最终返回。 |
| `onEditorEvent(callback)` / `offEditorEvent(id)` | 监听 ID / `void` | 显式注销监听；会话关闭后不应继续回调旧监听。 |

事件 JSON 至少有 `type`；命令结果有 `requestId`、`success` 或 `result`，错误有 `errorMsg`。关键事件为 `ready`、`modifiedStatus{modified}`、`commandDispatched{requestId}`、`saveCompleted{requestId,success,result,errorMsg,outputPath,modified}`、`returned/closed{outputPath,modified,dirty,success}`。`modified` 在返回事件表示最终内容净变化，`dirty` 表示仍有未确认保存的修改。`returned` 表示回到宿主，`closed` 是会话终止；命令已发送不等于保存完成。原生事件处理需要在主线程调用 UTS 回调。初始化进度、编辑事件和 Promise 成功是三个不同生命周期。

iOS UTS 的同步函数遇到无效配置或命令失败时发 `error` 进度/事件；返回请求 ID 的函数同时返回空串。调用方须订阅对应监听器。三参数 `editDocument` 将初始化、打开和最终返回错误转为 Promise 拒绝；中途保存失败留在会话并由 `onEditorEvent` 立即报告。初始化函数直接拒绝 Promise。这样避免 HBuilderX 5.34 把同步 `throw` 生成到未声明 `throws` 的 Swift 函数中。

## 原生门面的最小依赖

UTS 目前按 `import { CollaboraEditorBridge } from 'CollaboraEditorSDK'` 引用 `CollaboraEditorBridge.shared`，依赖下列 Swift 可见接口。签名是双方接入合同，实际生成框架后必须编译核对参数标签和 nullability。

```text
initialize(resourceBaseUrl, progress(phase,percent,loadedBytes,totalBytes,message), completion(errorMessage?))
prepareDocument(address, completion(fileURL?,errorMessage?))
openDocument(filePath, sourceUri?, userName, mode, webOptionsJSON?, enableTrackChanges, event(json)) throws
sendCommand(requestJSON) throws -> String
```

UTS 对无 scheme 相对地址先调用 `UTSiOS.convert2AbsFullPath`；以 `/` 开头的绝对路径原样交给 Swift。`prepareDocument` 负责 HTTP(S)、绝对本地路径和真实授权的 Provider URL 到可写会话副本的转换，失败给明确错误。`openDocument` 必须保障单会话、主线程展示和事件顺序。保存前确认编辑器输入法没有未提交的组合文本；若仍在组合，则保留会话并要求用户提交后重试。随后冲刷浏览器输入队列，发送唯一 ID 的消息经 WSD 到 Kit，收到 Kit 对应 ID 的回执后才生成并核验本地快照；不能接受任意 `.uno:Save` 或 WSD 本地 `pong` 作为保存证明。未修改保存发 `success=false,result=unmodified`，由最终 `returned` 决定空串。保存成功应以落盘结果为依据，最终 `returned` 才提供有效 exports 输出路径。引擎或资源加载失败不得伪装 `ready`。

`insertText` 的实际 Writer UNO 槽是 `.uno:InsertText`，参数 `Text`。Android 0.1.14 的 `replaceText` 公开签名保持不变；iOS 实际分发 `.uno:ExecuteSearch` 和 `SearchItem.*`，其中 `SearchItem.Command=3` 对应 Writer `REPLACE_ALL`。原 Android 包当前使用 `.uno:ReplaceAll`，该命令没有在本次检视的 Writer/Sfx 槽定义中找到；iOS 的命令完成仍须真机验证，`commandDispatched` 仅表明 JS 分发成功。

## 验收边界

### 返回状态序列

以下序列须在真机使用独立测试 DOCX 验证，重点检查源文件 SHA-256 不变、Promise 仅完成一次与返回路径可上传：

| 操作序列 | 预期返回 |
| --- | --- |
| 初始化期间字体注册失败，再次点击编辑 | 首次 Promise 拒绝；同进程第二次可重新进入初始化，不被业务会话锁误拦截。 |
| 打开并直接返回 | `''`，无导出副本。 |
| 编辑并保存，随后返回 | 当前已保存内容的本地绝对路径。 |
| 编辑并保存，再编辑、撤销到上次保存状态后返回 | 仍返回上次确认保存的内容；即使最后 `ModifiedStatus=false`，也不能把首次保存误判成未修改。 |
| 编辑后保存失败，未关闭时继续编辑并重试成功 | 失败发 `saveCompleted(success=false)` 并显示原生提示，保留会话；Promise 继续等待，最终只返回重试确认的副本。低层监听 `onEditorEvent` 可立即取得错误详情。 |
| 编辑后保存失败，仍有脏内容时退出或异常关闭 | Promise 拒绝；不得返回旧导出副本。 |

保存实现边界：页面先确认 IME 未处于组合态，冲刷输入队列并等待其发送状态稳定，再发送带请求 ID 的 Kit 消息屏障。WSD 将屏障转发到 Kit；Kit 在此前输入消息之后同步查询 COKit 状态，回送相同 ID 后原生才调用 `saveAs`。固定引擎源码 `desktop/source/lib/init.cxx` 中 `doc_saveAs` 入口持有 `SolarMutexGuard`，未指定 `TakeOwnership` 时使用 `storeToURL` 导出副本，不更改引擎文档 URL。原生随后核对文件非空、刷新并原子替换会话工作副本。以上是源码顺序与锁的依据，不能替代真机连续保存、中文输入法提交与断线重试验收；任一屏障或导出失败必须留在会话并报告失败。

若最终落盘副本无法读取或无法计算摘要，即使 `UIDocument` 关闭回调为成功也应报告失败；不能把它当作“未修改”。

两种独立宿主已由 HBuilderX 5.34 导出 iOS 资源，并完成真实 framework 链接、签名与上述设备闭环；uni-app x 最新 2.5.35 的编辑器、诊断插件和 ExtAPI 动态 framework 均已完成 arm64 原生编译。x 验收宿主为 `uni.uploadFile` 将官方 `uni-network-index.swift` 编入独立 DCloudUTSExtAPI；业务宿主仍须按 DCloud SDK 及实际使用的模块完整配置，不能将此独立宿主当作通用基座。r3 Debug/Release 候选已封装并校验；候选插件的 `app-ios/config.json` 声明 iOS 16.5，宿主最低版本需相同或更高；完整 XCFramework 放在 `app-ios/Frameworks`，不写入用于系统库的 `config.json.frameworks`。仍须分别验收：DOC 与 DOCX 的更多无修改场景；连续两次保存后的输出；中文输入法未提交候选时保存失败但可继续编辑，提交后重试；只读来源、HTTP/ATS、真实授权的 Files/iCloud Provider；x review 空作者和更多 final-view 状态；加载超时、保存失败及退出后的恢复副本。FTP/FTPS/SFTP 均不支持。DCloud 文档说明 UTS iOS 编译为 Swift、`app-ios/Frameworks` 放置 framework/xcframework 及 `config.json.deploymentTarget` 语义：[UTS 插件介绍](https://doc.dcloud.net.cn/uni-app-x/plugin/uts-plugin.html)、[iOS UTS 开发指南](https://uniapp.dcloud.net.cn/plugin/uts-for-ios.html)、[本地路径转换](https://doc.dcloud.net.cn/uni-app-x/uts/utsios.html)。

### 当前真机覆盖

| 场景 | 当前证据 |
| --- | --- |
| 普通 uni-app，DOCX 编辑保存并取回 | classic 2.5.15 及后续包完成；源 SHA-256 未变。 |
| DOC 编辑保存 | classic 08 对真实二进制 DOC 输入 `19:44:15`，取回后用 CFB 与 LibreOffice 转文本核对。 |
| review 指定作者输入 | classic 09 导出 DOCX 的 `w:ins` 含指定作者。 |
| review 空作者降级 edit | classic 09 输入 `20:00:48`，导出修订插入数 `w:ins=0`。 |
| review 指定作者无输入 | classic 10 返回空串。 |
| view 越权尝试 | classic 10 点击编辑入口尝试输入，以及直接发送 `setviewreadonly=false` 和 `.uno:InsertText` 后，工作副本 SHA 与源相同；classic 11 真机验证只读 UI。更多直接写入路径仍待验收。 |
| `uni.uploadFile` URI | classic 09 诊断：编码 URL 无文件分片，解码 URL 与绝对路径上传 SHA 一致；classic 10 三参数入口原样返回的绝对路径直传 HTTP 200，服务端 SHA 与设备取回一致。 |
| 低层 UNO 桥接与撤销 | classic 17 真机四组调用（仅 command、command 与空对象、三参 true、三参非空对象）均返回请求 ID 与 `commandDispatched`；保存 FIRSTMARK 后插入 SECOND 再撤销，最终取回 DOCX 保留 FIRSTMARK 而无 SECOND，证明该次 Undo 的实际文件内容。 |
| 低层公开 `openDocument(options)` 与非空 UNO 参数 | classic 18 真机从 JS 外部入口传完整 options 和 HTTPS 文档，收到 `ready`；未修改关闭的 `returned.outputPath=''`。随后发送带非空参数的 UNO 命令，`saveCompleted=true`，取回 DOCX 首段为 `UNO-PAYLOAD`，输出 SHA-256 `a02231a15f903575529fb08979d6b52e8658ba60e689e6e80b3671f7e858cc2f`。 |
| uni-app x | 最新 2.5.35 以本轮 UTS 源真机编辑、保存、返回并取回 DOCX，首段含输入 `22:06:42`，输出 SHA-256 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`，原件 SHA-256 不变。先前 2.5.27 验证 view 拒绝解除只读与 UNO 输入后空串、指定作者 review 的 `w:ins` 与无输入空串；2.5.29 验证 DOC 编辑保存及真实 `uni.uploadFile` HTTP 200 且服务端 SHA 与设备输出一致。空作者 review 仍待实测。 |

二次保存与撤销、中文输入法组合提交、保存失败后重试、HTTP/Provider 不同来源、x review 空作者、final-view UI 与更多直接写入路径、连续会话等仍须分别实测；浏览器直接 `insertText` 不能代替中文输入法验收。以上源码合同与编译证据不能替代设备结果。
