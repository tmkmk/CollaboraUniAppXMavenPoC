# Collabora iOS 插件（开发中）

## 当前实现

- `CollaboraRuntimeManager/ResourceLocator.swift`：区分随包资源与插件私有资源、暂存、profile、会话、输出目录；限制相对路径和符号链接越界，只有可重新下载的数据排除备份。
- `CollaboraRuntimeManager/DocumentWorkspace.swift`：协调读取 security-scoped 本地 URL，创建可写 DOC/DOCX 副本；引擎确认保存后才能调用导出，输出文件不覆盖原件或之前的上传文件。
- `scripts/capture-baseline.py`：记录当前业务接口、补丁、上游提交和工作树差异的哈希，不修改参考项目。
- `scripts/prepare-engine-source.py` 与 `configure-engine.sh`：固定上游源码、校验传输归档，准备 CPiOS 引擎配置。

`ResourceManifest.swift` 已实现原始清单字节 Ed25519 验签，以及版本、挂载白名单、路径、哈希和大小约束。`ResourceDownloader.swift` 提供 HTTPS 下载、同源重定向限制、大小和 SHA-256 校验、下载取消及会话释放。安装器负责安全解包、逐文件校验、原子激活及离线缓存复验；下载器不能自行激活资源。

2026-11-18，资源模块的 Mac 测试已通过。另从实际部署的 HTTPS 服务完成清单验签、126069557 字节字体包下载、原子安装、318 个字体注册和离线复验，专项测试 1/1 通过。上述均为 Mac 侧证据，不代表 iPhone 编辑器、文件 Provider 或保存验证通过。当前集成目标最低 iOS 16.5。

当前动态资源包仅包含 318 个字体；词典及其余引擎资源仍随包。原生引擎、桥接代码及 Web 编辑器 JS/HTML 放在签名包内；初始化资源地址由宿主配置传入。版本及签名不兼容的数据不会激活。当前框架仅包含 iOS 真机 arm64，最低 iOS 16.5，不包含模拟器架构。

构建恢复脚本：`normalize-build-text.py` 仅规范远端独立源码中的 UTF-8 构建文本及 shebang 脚本换行；`import-build-cache.py` 按固定源码 `download.lst` 的 SHA-256 校验复用缓存；`build-engine.py` 记录后台构建状态并预留 12 GiB 磁盘空间。缓存传输完成不代表引擎构建成功，应查看远端 `logs/engine-build-status.json` 与日志。

## 尚未完成

原生引擎及 Debug、Release framework 已成功构建；普通 uni-app 与 uni-app x 独立宿主均完成过编译和签名。普通 uni-app 已在 iPhone 完成 DOCX 和二进制 DOC 的浏览器输入、保存、返回和文件内容核验，原件哈希未变；同一进程重开文件且不修改返回空字符串。MobileSocket 空闲后误断已修复，并通过空闲约 39 秒后编辑回归。修订输出已核验指定作者，空作者降为编辑模式；classic 10 修订模式不输入退出返回空字符串，三参数返回路径直接用于 `uni.uploadFile files.uri` 已成功，接收端与设备文件哈希一致。classic 11 已验证只读界面和后端拒写，classic 13 已验证公开 insert/save/replace/close；classic 17 的四组 UNO 参数均取得 requestId 和 commandDispatched；实际执行首次输入并保存、再次输入后撤销并关闭，返回非空副本，取回内容仅保留首次输入。classic 18（2.5.34）已用公开 openDocument 完整 options 和 HTTPS 地址实机打开至 ready，未修改关闭返回 success=true、空输出；UTS 自行准备会话副本，未使用验收私有准备接口。uni-app x 2.5.27 已真机验证 DOCX 编辑保存、view 只读和强制写入拒绝、review 指定作者修订及无输入返回空串；2.5.29 补齐 uni-network 后已实际上传，服务端与设备文件 SHA-256 一致。真实键盘与输入法、Files/iCloud Provider、失败注入和手机离线恢复仍待验证。当前文件不能作为全部功能已验收的声明。接口说明见 `../../docs/ios/API_CONTRACT.md`，实时证据见 `../../docs/ios/DEVICE_ACCEPTANCE.md`。

`DocumentWorkspace.exportAcknowledgedSave()` 只负责复制已经完成保存的工作文件，不自行判断文档是否修改，也不触发保存。后续桥接必须等待引擎确认最终修改已落盘；未修改由会话层返回空字符串。失败保留工作文件，禁止提前成功返回。

## 设备与构建范围

Windows 已识别用户 iPhone，其 UDID 被当前开发描述文件覆盖。设备日志、截图及网页检查器连接已打通，独立普通 uni-app 验收应用已安装运行。远端 Mac 负责编译，Windows 负责安装和调试。不得把通道连接或文档显示成功写成编辑保存已通过。

上游源码有用户未提交的 Android/Web 修改；Mac 使用固定提交的独立归档，Android 行为差异须逐项移植，不盲目应用 Android 补丁。完整方案见 `docs/IOS_PORT_0.1.14_DYNAMIC_RESOURCES_PLAN.md`，通用复建说明见 [BUILDING.md](BUILDING.md)。

## 源码与资源获取

交付目录中的 `Package.swift`、`CollaboraRuntimeManager`、`CollaboraEditorBridge` 和 `scripts` 是本次 iOS 候选的源码及复建入口；脚本针对隔离 Mac 构建环境，需先核对路径、工具链与配置，不能直接当作通用一键构建。上游 Online/Engine 固定源码、外部依赖和 DCloud 对应原生 SDK 须另行取得；交付包不包含完整上游源码、证书或签名私钥。上游提交、归档摘要、补丁顺序及许可证据范围见 [资源交付验证记录](../../docs/ios/RESOURCE_DELIVERY_VERIFICATION.md) 和 [API 合同](../../docs/ios/API_CONTRACT.md)。

动态字体是单独资源制品，部署目录为 `https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1/`，须保持 `manifest.json`、`manifest.sig` 和清单引用的 ZIP 一致；宿主以 HTTPS 资源前缀配置，公钥与构建标识随 framework 配置。许可证原文和来源证据随交付包的 `third-party-notices/` 提供，具体适用条件及完整第三方依赖仍需审核。
uni-app x 2.5.35 最终三参数冒烟已在 iPhone 通过：通过 WebKit 输入 `22:06:42`，保存取回的 DOCX 首段匹配，输出 SHA-256 为 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`；HTTPS 原件 SHA-256 仍为 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`。WebKit 输入证据不等同真实键盘和输入法验收。