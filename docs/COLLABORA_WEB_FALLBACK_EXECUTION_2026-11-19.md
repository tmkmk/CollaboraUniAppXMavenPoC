# Collabora Web 两层兜底实施记录

## 已确认合同

- 用户于2026-11-19批准在pub→oo同域子路径部署。
- 公网前缀为`https://oo.gzjtjt.cn/collabora/`，子路径app/api/wopi；原OnlyOffice保持`/oo/`。
- 原生编辑为首选，Web为插件层的打开失败兜底；Web服务地址从插件初始化传入，不能写死在可移植插件。
- 插件层最终失败后，应用按自身已有业务能力决定OnlyOffice兜底；插件不能依赖OA、OnlyOffice或应用登录实现。
- mdy-app实际仅OA正文已有OnlyOffice兜底，其他附件/聊天不得伪造同等能力。
- 仅安全的打开前失败可切换；编辑ready后保存失败保留会话，不自动切换引擎并丢失修改。进程级原生崩溃无法由同进程JS即时捕获，恢复需单独验证。
- 原生与Web的view/edit/review、用户姓名、最终显示、输入/保存/返回语义须按现有业务核对；不能以同属Collabora宣称像素级界面一致。
- 本轮不提交/推送Git、不云打包、不改原件，不重启原OnlyOffice。

## 分工与文件所有权

- 主：服务器部署、反代、基础设施、接口裁决与实施记录。
- ios_resources：`web-online/gateway/**`、`web-online/editor-shell/**`。
- ios_api_contract：`web-online/plugin/**`和mdy-app插件共享门面/页面，不改应用层OnlyOffice。
- ios_windows_acceptance：mdy-app的`utils/collabora-editor.ts`、`utils/wordDocuments.ts`、`utils/collabora-web-config.ts`、`pages/newOa/document.vue`、`pages.json`。

## 环境动作（进行中）

- 原OnlyOffice容器和服务已只读检查运行正常，JS/healthcheck HTTP 200，oweb静态资源200。
- oo的3000根处理函数为空导致超时，不属于未启动，本轮不重启。
- 已在oo建立`/data/collabora-online`独立目录，记录旧容器ID和启动时间。
- Docker Compose v5.8.0从官方发行版取得并校验SHA-256，安装在任务tools目录，通过独立cli-plugin软链接启用；未升级Docker daemon。
- Collabora CODE 26.04.6.1.1 linux/amd64解析到digest `sha256:e8a9caffcd91ded3f2415ac5461b52b516a209d27633db6aa2bfbeef8d681660`，通过Windows受校验crane拉取，之后转运，已启动且健康检查通过。

## 授权设计

插件初始化还需临时授权提供函数，凭据由业务提供。网关支持固定issuer/audience的短期JWT用于隔离验收；APP不得持有签发密钥。可配置可信OA profile验证器，由现有OA Bearer+tenant-id验证身份，固定上游为`https://o2oa.gzjtjt.cn/admin-api/system/user/profile/get`。实际线上租户过滤拒绝越权必须验证，不能因客户端提交tenantId就信任。

## 中断恢复后的实测记录

- 已确认 Collabora gateway active、CODE 容器 healthy；原 OnlyOffice 容器仍为原启动实例，`/oo/healthcheck` 返回 true。
- pub 同域 `/collabora/` 反代已生效；9980/18080 仅允许入口服务器访问，没有新增公网服务端口。
- 新网关与 shell 部署于 `/data/collabora-online/releases/resume-20261119`；current 已切换，initial 保留供回退。
- 已核验 OA 线上 JAR 与生效附加配置：多租户过滤关闭、SSO 只允许租户 1。网关固定 profile 身份域为 1；不声称 profile 返回了令牌租户。
- 使用真实 OA 会话验证：错误租户 999999999 导入返回 401；租户 1 导入和创建会话均返回 201。测试使用合成 DOCX，不修改用户原件。
- 浏览器 edit 输入时间戳后导出已实测：5130 bytes，SHA-256 `1398fe28503e216f53743e48fbf8409f5e614cdf5dd3eeb4c842af28797adf9e`，ack 204；该结果不代替 App 内验证。
- 恢复后 edit 不输入直接保存，浏览器与服务端均返回 unchanged，未生成导出。
- HBuilderX 当前 mdy-app 代码编译成功；指定本地基座 APK 为 2.00.26/20026。手机连接正常，但两次安装被系统以 INSTALL_FAILED_USER_RESTRICTED 拒绝，尚未完成新代码手机验收。备用模拟器启动中。

## 尚未完成

浏览器 review 作者、view、未修改退出及输入后立即保存已通过，详见下方证据；App WebView 文件返回、跨平台设备回归、故障注入与 OnlyOffice 兜底回归仍未完成。任何源码或单元检查通过均不代替这些结果。

## 补充验收证据

- 网关定向测试：`node --test gateway.test.js profile-auth.test.js`，3 项通过，无失败。
- mdy-app 合同测试：29 项通过、1 项既有 TODO。TODO 是原生收到 dirty=false 却没有保存确认后的返回语义，不能把此项记录为通过。
- Web view：实际 `isEditMode=false`，保存返回 unchanged。
- Web review：实际 TrackChanges=true、ShowTrackedChanges=false；真实键盘输入 `WEB-REVIEW 2026-11-19 09:16:39 ` 后导出 version 2，5281 bytes，SHA-256 `a318ab86f166290475e54e0c2392d123a5c5ceedf0637afbe1578baee62924e4`，ack 204。解包 DOCX 确认 w:ins、author=Web验收作者、trackRevisions=true。
- 上述测试使用合成文档，没有覆盖用户原件；浏览器证据不代替 Android/iOS WebView 验收。

## 当前运行配置与回退

- 当前程序软链接：`/data/collabora-online/current` → `releases/resume-20261119`。
- 配置：`/data/collabora-online/deploy/gateway.env`，仅服务器读取；不提交密钥。
- 当前认证：profile + 固定服务端身份域 1；客户端不能自由选择租户。
- 如需恢复旧隔离验收版本，可切 current 回 `releases/initial`，同时恢复 `backups/gateway-before-profile.env` 后重启 `collabora-gateway`。仅切程序而不恢复配置会与旧鉴权要求不兼容。
- 旧 OnlyOffice 不在本轮回退范围内，不需重启。
- 手机安装被系统拒绝，等待用户开启 USB 安装；备用 AVD 卡在内核启动，已要求停止本次启动进程，保留 userdata。
## 最后一次浏览器回归

- edit 不输入 → unchanged；view 只读 → unchanged；review 初始化后不输入 → unchanged。
- edit 真实输入 `WEB-EDIT 2026-11-19 09:18:11 ` 后下一条操作立即保存 → ready，version 1，5162 bytes，SHA-256 `9cde4ebb6db7a189fdf43760f5fd5f078e991ee34a639397e467b4fd094aab3f`，ack 204，导出 DOCX 无 w:ins。
- 该输入/保存序列经过浏览器自动化命令调度，不证明零时延或所有中文输入法组合态竞态已经覆盖。
- 服务最终复查：gateway active、CODE healthy、OnlyOffice healthcheck=true。
- Android 指定基座 SHA-256：`2CECEA79D7FA910DE01CD681E333CC81B2BD2BF90322AF2DDCBBB701F22BFADF`。设备验证记录位于本机 `%TEMP%/collabora-android-resume-2026-11-19.md`。
## TS 输入移交补充修复

- 修改 mdy-app `utils/collabora-editor.ts`：仅原生初始化安全失败时，把已准备的可写副本交给 Web。公开三参数 Promise 不变，ready 后失败仍保留修改副本，不切引擎。
- 避免空地址选择、content URI、FTP 已下载副本、无扩展名 HTTP 响应文件名在 Web 兜底时丢失；其中选择/content/无扩展 HTTP 已通过模拟测试，FTP 此次未做在线验收。
- Web 成功、取消、失败及鉴权提前失败均统一释放移交的输入副本，导出输出不被删除。
- 新增测试在 `tests/collabora-entry-contract.test.cjs`；三份合同测试合计 29 通过、1 既有 TODO。此次 TS 补充改动尚未重新 HBuilder/设备验收，不能与先前 HBuilder 编译结果混为一谈。
- 没有 Manifest/Java/AAR 变更，本轮无需重新生成原生基座；后续仍使用指定本地 APK。
## 手机安装权限恢复

- 用户开启 USB 安装后，09:25:11 已通过 HBuilderX 安装指定本地 APK 并启动应用；此前安装阻塞解除。当前进入手机业务验收阶段，安装成功不代表编辑回传已通过。

## 手机联调发现的兼容修复

- 真机 App JS 没有全局 URL，原共享门面在初始化时报错。已移除该依赖，采用限定 HTTPS ASCII 主机、合法端口、固定 /collabora/ 前缀和同源会话路径的校验；不支持任意 IPv6/国际化主机前缀，不放宽到任意跳转 URL。
- Web 保存重试先读取现有结果；ready/pending 不重复 finalize。ack 失败后复用同一持久化副本，取消时明确保留路径。
- `tests/collabora-web-save-retry.test.cjs` 4 项通过，VM 故意不提供 URL 全局。该结果不代替手机回归。
- `pages/test.vue` 增加仅开发模式可见的故障注入按钮，注入明确的原生 pre-ready/closed 错误来验 Web 兜底；不会改变正式入口原生优先策略，不视作真实进程崩溃恢复验证。
- App 客户端尚未重算导出文件 SHA-256/长度，服务端摘要确认与浏览器下载校验不等同于移动端文件完整性校验。
## 经典 uni-app 条件编译修正

实际 Android app-service.js 曾只包含“当前平台不支持”的占位函数，未导入原生 UTS 代理。普通 TS 的 APP-ANDROID 条件不适用于经典 uni-app，已改用 APP-PLUS；运行时仍检查 plus.android。

新增 mdy-app `uni_modules/mac-collabora-editor/utssdk/app-ios/index.uts` 仅为当前业务所需六函数的“不支持原生”薄适配，确保不会引入 Android 类型。它没有实现 iOS 原生编辑，未覆盖 PoC 已有 iOS 开发成果，也尚未进行 Swift 编译。当前 mdy-app iOS 仍进入 Web。Android 重新编译后的原生代理和真实编辑需继续核验。
# 追加状态：mdy-app iOS Web 验收准备

2026-11-19 中断部署已补齐：Chrome87 polyfilled overlay、gateway 壳页面窄 CSP、shell 输入冻结兼容处理已上线。旧文件备份在 oo `/data/collabora-online/backups/ios-web-resume-20261119/`。仅重建 Collabora engine 并重启 gateway，原 OnlyOffice 未重启。

公网 bundle 实际下载 SHA-256：`b391360f7b0a46dbb4659d4f30e31b7a89cbd09227083e916e2f3c6402400e0d`；壳页面 HTTP 200、gateway active、engine healthy、OnlyOffice healthcheck=true。当前未连接 iPhone，尚无本轮 iOS 编译及保存回传证据。未提交推送 Git、未云打包。

用户本次验收对象为 mdy-app 内 iOS Web，不是独立原生包。操作及未完成事项见 `D:\Code\mdy-app\docs\collabora-web-resume-and-ios-acceptance-2026-11-19.md`。后续优先参考该文档最新状态，避免重复执行下方历史部署计划。

