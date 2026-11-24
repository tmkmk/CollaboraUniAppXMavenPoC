# iOS 插件开发恢复记录

## 最新集成状态（优先于下方历史记录）

### 最终交付状态

classic 18 / 2.5.34 与 uni-app x 2.5.35 的最终设备回归已完成。x 2.5.35 实际输入 `22:06:42` 后保存返回，取回 DOCX 首段匹配，SHA-256 为 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`；原件摘要不变。设备调试连接已释放。交付文件及未验证范围以 `DELIVERY_2026-11-18.md` 和 `DEVICE_ACCEPTANCE.md` 为准，以下为保留的过程记录。

### 最后接口回归

- classic17 的 UNO 四组参数形式已通过；真实保存后再次插入并 Undo，取回文档只保留首次保存的 `FIRSTMARK`，SHA-256 `627d814b950a50e87a3cfafe1c8e76ef1c1e71205dd56de9e3347767b143ed4d`。
- 公开 `openDocument` 已由 UTS 内部创建工作副本，三参数入口改用私有打开函数避免重复复制；地址规范共用，准备期间锁定并发。classic18 直接传完整 options 和 HTTPS 地址正常打开，无修改关闭输出为空；另使用非空 UNO 参数插入 `UNO-PAYLOAD` 后保存，取回文件 SHA-256 `a02231a15f903575529fb08979d6b52e8658ba60e689e6e80b3671f7e858cc2f`。三参数无修改空串也已再次验证。
- 最新 UTS 已通过 classic 原生宿主构建及 uni-app x 模块编译；x 2.5.35 已编译签名并安装回归中。r3 原生框架保持不变；SDK 交付索引见 `DELIVERY_2026-11-18.md`。
- Windows 动态字体迁移 ZIP 已从现有 HTTPS 服务只读取回并验签，三个成员的大小与摘要核对通过。无重新发布、云打包、Git 提交或推送。

### 收尾状态：21:40

- uni-app x 2.5.27 已完成 DOCX 输入保存、view 拒写、review 作者及无修改返回；2.5.29 已完成二进制 DOC 输入保存和返回路径原值上传。上传返回 HTTP 200，服务器与设备输出 SHA-256 一致；详见 `DEVICE_ACCEPTANCE.md`。旧 2.5.22/25 的启动问题已由后续构建取代。
- 普通 uni-app 的 `insertText`、`replaceText`、`saveDocument`、`closeDocument` 已有真实调用回执和文件证据；公开 `executeUnoCommand` 的 JS 到 UTS 参数桥接仍在设备隔离验证。不能将命令调用失败计作撤销验证通过。
- r3 Debug/Release 框架已完成逐文件大小与 SHA-256 核对；最终插件交付 ZIP 等待上述公开 API 收尾后生成。Release 构建通过不等于 Release 真机功能验收通过。
- 临时上传验收服务及专用 Nginx 配置已精确移除，站点配置检查及重载成功；字体与测试源文件未删除。设备自动化只在每次操作期间连接，不保留常驻 Inspector 或系统日志采集。

### 更早集成记录（已由上方后续结果取代）

- uni-app x 2.5.25 已修复缺失 KSCrash 依赖，签名检查与 `@rpath` framework 审计通过；6044 个 ZIP 成员增量重组校验通过，iPhone 安装启动成功。当前停在官方示例原生宿主的 `Open uni-app x` 按钮，尚未进入业务页面；正在为独立验收宿主增加一次自动进入及受控场景配置，不将启动成功当成编辑验收。
- classic 13 已取得公开 `saveDocument()` 的真实成功事件：输入后请求 `1795007020731-10` 返回 `saveCompleted success=true modified=true`。保存后继续编辑并撤销的独立时序仍在回归，尚不计为通过。

- uni-app x 2.5.22 已传至 Windows，180136752 字节，SHA-256 `7d1f4bc42bf42c1f532f0f3799ae53d31403e113bf8b18e4eeb4ccf8a5ac6ea6` 与 Mac 原包一致。设备安装成功，启动却因 `DCloudUTSExtAPI.framework` 所需的 `@rpath/KSCrash.framework/KSCrash` 未嵌入而被 DYLD 终止；证据位于仓库外 `C:/Users/macxi/.collabora-build/x-crash.ips`。正在修复独立宿主动态依赖，尚未进入 x 编辑器业务验收。
- classic 13 的低层 API 诊断包已构建，正在增量传输；后续以真实 `saveCompleted` 和文件内容核验公开保存及连续编辑流程，不能用网页菜单点击替代该证据。

- classic 11 已安装：view 点击编辑入口前后均为 readonly、contenteditable=false；直接发送解除只读与 UNO 插入命令后关闭，取回会话工作副本 SHA-256 仍等于源 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`。只读 UI 与本次对抗路径通过，不等于所有协议命令均已穷尽测试。
- r3 候选已包含 token mutex 与只读 UI 补丁，Debug/Release 均编译成功，日志 `framework-readonly-final-{debug,release}.log`。Windows 已取得 `build/ios/sdk-candidate-20261118-r3.zip`，SHA-256 `7058dd1dfc70379ab2bb165b1ac3ef2e02014ea4086a32698781a2a62297eddb`；解压后 Debug/Release 各 5720 文件逐项大小与 SHA-256 核对通过。资源清单为 `a63e426e3d6addfa3c5203f8a8e86bcd032b39afa4334c7eb403ee712b736377`。此为构建和制品证据，新设备回归尚在进行。
- classic 10 三参数返回的绝对路径原值直接传给 `uni.uploadFile files.uri` 已获 HTTP 200；服务器与设备取回文件 SHA-256 均为 `dd30931ad5ae97f1e5ee23032a9b181628ea3cd9d5524d00897e50dcfe6b2a44`。
- classic 10 真机回归：有效作者 review 不输入直接关闭已返回空字符串；view 点击编辑并尝试输入后，拉回工作副本 SHA-256 仍与源一致。但只读前端仍可呈现编辑状态，正在修复入口，尚不宣布只读验收完成。
- token 跨线程同步补丁首次 Debug 编译发现 MobileApp.cpp 方法重复定义，已修正幂等判断并收敛重复块；随后 Debug/Release 均通过。

### 20:10 及此前记录（后续结论以上方为准）

- 20:10 后：修改基线与权威只读会话补丁已应用于 Mac 独立源码。`Library_sofficeapp` 定向重编及 Debug/Release framework 均 exit 0，日志 `framework-baseline-readonly-{debug,release}.log`；Release 二进制 `nm` 确认含 `_collaboraMobileResetModified`。CE SHA-256 为 `ec073858157c62459447a62f8820a838cdff57b17efd389006c76ff4a6d61104`，固定资源清单仍为 `389480339ff7d8847e189c18544d12ccc94cd54809d0d328bb73a615c80e1a5f`。新包设备回归尚待进行。
- 本次只改引擎 `desktop/source/lib/init.cxx`，`build-engine.py --target Library_sofficeapp` 可定向重编；默认仍保持完整构建。首次 root make 因编译无关模块被主动终止，不能把该轮 exit 1 当成未解释的代码失败。首次条件宏不匹配导致函数未编入，已改 IOS 条件并重新编译、核对符号。
- classic 09 的 review 实际输入导出已在 DOCX `w:ins` 验证时间戳 `2026-11-18 19:58:34 ` 与 `w:author=Acceptance`。但 review 无输入退出误返回非空仍待修；view 点击编辑按钮可转 edit，已定位 MOBILE LocalStorage 将可写工作副本误当成编辑授权，正在修复后端会话权限。
- 三种上传路径逐次验收：含 `%20` 的原始 file URL 返回 HTTP 400、multipart 仅 38 字节且无文件；解码 file URL 和解码绝对路径均 HTTP 200，20750 字节文件 SHA-256 `c5d21120663ad5c590dc4cf301e22026397529ef5eec3b01827ffa1ead201343` 与手机取回副本一致。高层三参数入口正在统一返回兼容路径，不能将旧接口版本写成已修。
- view 关闭曾出现一次真实 SIGABRT，栈在 WebKit `Inspector::RemoteConnectionToTarget::close()` / `__cxa_pure_virtual`。改为延迟关闭、先正常断开 Inspector 后，一次回归正常返回空串且进程仍在；这是调试连接生命周期关联证据，不能据此声称所有退出场景无崩溃。
- classic 09 已包含模式初始化修复，设备确认有效作者 review 可打开，权限为 edit、TrackChanges=true、ShowTrackedChanges=false；但未输入直接退出返回非空文件，仍违反无修改返回空字符串契约，正在修复初始化基线。view、实际修订作者和三种上传路径仍在回归，不能声称全部模式通过。
- classic 08 新包已验证打开后空闲约 39 秒再进入编辑，连接维持 OPEN；再次 DOCX 输入、保存返回和内容检查通过。19:44:15 二进制 `.doc` 样本也完成输入保存，Windows 取回后 CFB 魔数正确，LibreOffice 转文本首行含本次时间戳，输出 SHA-256 为 `3fba283aba2f4403217b26d79c0c885d1c683b6a11a359cfc5ec6f32dee87e6d`；服务器原 DOC 哈希不变。
- 上传测试当前收到不含文件的 multipart 请求，正在对同一保存文件比较原始 file URL、解码 URL 和绝对路径。不能将“保存文件可读取”写成 `uni.uploadFile files.uri` 已兼容。
- MobileSocket 真实在途计时补丁已完成交叉审查、隔离桩检查及 Web 构建。Debug / Release framework 已重建，日志 `framework-mobile-socket-{debug,release}.log` 均 `BUILD SUCCEEDED`；两套随包资源清单 SHA-256 均为 `389480339ff7d8847e189c18544d12ccc94cd54809d0d328bb73a615c80e1a5f`。上个资源包保留为 `CollaboraResources.pre-mobile-socket.bundle`。该修复的设备回归仍待新验收包。
- 19:23，classic 2.5.15 (20515) 在 iPhone 完成首轮真实编辑保存：正文标题前输入 `2026-11-18 19:23:07 `，保存返回宿主，Windows 从设备 Documents 取回 `classic-saved-192307.docx` 并解析首段确认时间戳。输出 SHA-256 为 `3839e1a7c0fe0276daa4592d25fea8a094b128a5978f2842e0b3cafa523e671a`，本地源哈希未变。输入通过 Web Inspector 调用浏览器输入路径完成，不是物理键盘点击；未直接修改 DOCX XML。未修改返回、修订作者、连续打开及 uni-app x 尚待设备验收。
- 随后同一进程再次打开源 DOCX，不修改直接关闭，Promise 返回空字符串，宿主按钮恢复。服务器 HTTPS 原件重新下载 SHA-256 仍为 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`，原件未被编辑流程覆盖。
- 间歇重连原因：MobileSocket 在新请求突发达到并发上限时，以最后收到非空数据的时间判断超时；空闲后可能在请求仅等待数百毫秒时提前关闭，随后请求均返回 HTTP 200。已修正真实在途请求计时，classic 08 的空闲后编辑回归通过；不代表所有网络异常场景已覆盖。

### 先前构建及定位记录（状态以以上最新验收为准）

- 输入屏障修复后的 Debug / Release 均重新构建成功（`framework-input-barrier-{debug,release}.log`）；两套 framework 内资源清单 SHA-256 均为 `ca190e828f3dc9735040214e9df24b9240562303b1fef137def010d69535b98f`。旧资源包保留为 `artifacts/CollaboraResources.pre-input-barrier.bundle`。新设备包仍待安装回归，不能将构建成功认作保存成功。
- 真机已查询安装版本为 2.5.14。一次新会话已进入 edit，WebKit 产生 `insertText` 输入事件；仅隐藏输入区中观察到时间戳，不能据此认定 DOCX 已修改。保存检查所用 `ChangeOutbox` 在实际压缩页面中为 `undefined`，已定位明确阻塞，正在添加随签名包交付的窄范围输入队列接口并重建。旧包测试已暂停，设备日志与 Inspector 已释放。
- 最新 iPhone 验收包已通过字体初始化并打开测试 DOCX，正文及中文可见。CoreText 重复字体名仅在解析出的实际 PostScript 名称逐字匹配时复用，避免把系统回退字体误判为成功。点击进入编辑后出现重新连接，页面 socket 为 CLOSED、权限为 view；正在核查消息链与设备日志，尚未验证输入或保存。
- 真实 HBuilderX Swift 输出暴露 UTS `finally` 清锁未覆盖初始化异常的问题；已改显式 catch/成功路径清锁。2.5.12 在同一 iPhone 进程连续调用两次，均重新到达字体注册、不再误报已有编辑会话，此失败重试场景已验证。
- uni-app x 独立宿主 2.5.10 已实际编译签名，但早于后续 UTS/字体修复，不能作为最终验收包；需待 classic 基础链路稳定后重包安装。
- Debug / Release 已重新构建成功，Swift 公共接口不再要求宿主提供内部 `CollaboraRuntimeManager` / `ZIPFoundation` 模块搜索路径。
- 已修复“保存后再次编辑并撤销到已保存状态”误返回空字符串；桥接桩环境 3 项检查通过，真实设备场景尚待执行。
- 设备 arm64 XCFramework 候选已生成：`~/collabora-build/artifacts/sdk-candidate-20261118-r1/{Debug,Release}/CollaboraEditorSDK.xcframework`。Debug 515267778 字节、Release 505562495 字节（含清单统计的全部框架文件）；不包含模拟器架构，不表示设备验收通过。
- 新增 `sdk/ios/scripts/package-framework.sh`：只封装已构建框架、拒绝覆盖已有交付目录、检查内部模块泄漏并生成逐文件 SHA-256 清单；已通过 shell 语法检查及实际 Debug / Release 封装。
- classic 独立基座 2.5.4 (20504) 已完成原生构建和签名。首轮 IPA 在 iPhone 安装时失败，已定位归档内 6068 个 macOS AppleDouble 元数据文件导致设备签名验证失败；使用 `ditto --norsrc` 重新封装后，Windows installation_proxy 返回安装成功。设备查询版本为 2.5.4，DVT 启动 PID 15287，截图已显示独立验收页；此时尚未打开文档。
- 本阶段未修改 mdy-app，未提交或推送 Git；设备编辑、保存、无修改返回、修订作者及 x 宿主仍需真实验收。

## 18:13 构建完成点（优先于下方历史状态）

- 完整 CPiOS 引擎构建 `exitCode: 0`，真实 `ios-all-static-libs.list` 和 iOS 资源已生成。
- 独立资源 bundle 已创建并逐文件校验，5706 个文件、295993875 字节；除随包 NotoColorEmoji 外，318 个字体由签名动态包提供。
- `CollaboraEditorSDK` Debug、Release 均 `BUILD SUCCEEDED`。首次完整链接发现缺少显式 UIKit 链接，已修正工程生成及附加脚本后通过。Debug 二进制约 208 MiB，完整 framework 约 506 MiB。
- `vtool` 确认 Debug 为 iOS 真机、最低 iOS 16.5；`otool -L` 显示自身 `@rpath` 与系统依赖，无 Mac 构建目录动态依赖。
- uni-app x 两个插件已通过真实 Swift 编译；普通 uni-app 编辑器插件已通过 iOS arm64 类型检查。最终宿主链接、签名安装与真机功能仍待验证。
- 本地宿主打包进入执行阶段；本次没有云打包、没有修改 mdy-app 或提交 Git。

## 后续核对：网页检查器与真实资源服务

- 最新桥接实现已通过 Xcode 编译，链接仍因引擎静态库清单尚未生成而失败；没有可交付的完整 framework。引擎正在编译 Writer 模块。
- 修正独立 framework 的 Debug 宏，确保 `WKWebView.inspectable` 真正在调试构建启用。手机开启网页检查器只是另一半条件；Release 不开启此调试开关。
- 实际线上字体目录已在 Mac 完成全量 HTTPS 下载、验签、逐文件校验、原子安装、318 字体注册与离线复验。最新安全修补后的专项测试 1/1 通过，18.941 秒；并非 iPhone 验收。
- 字体来源与许可证资料已原样部署至 `https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1-notices/`。OpenSymbol 保留上游多项许可和版权资料，未自行推定许可组合或声称完成法律审核。
- 普通 uni-app 与 uni-app x 不能混用离线宿主。classic 集成脚本已拒绝 x manifest；官方 5.34 蒸汽版 uni-app x SDK 已独立下载并校验 HTTP Content-MD5，x 宿主仍需 ExtAPI 和 UTS 框架集成。
- 保存候选补上 final-view 实际状态确认、输入法组合中保护及输入队列检查、加载超时后迟到 HULLO 防护。未知 webOptions、未实现的非空 iOS sourceUri 会明确拒绝，不静默忽略。
- 所有保存、修订作者、连续两次编辑及上传路径能力仍待真实 iPhone 验收。

## 2026-11-18 17:45 更新（以下旧记录已被本节取代）

- 依赖缓存已按 download.lst 核验导入，不再等待传输。CPiOS `make -j4` 运行中，状态见 `logs/engine-build-status.json`；完整引擎尚未完成。
- Mac 独立副本的构建脚本、补丁和字典 CRLF 已规范化；重新配置后宿主工具目录正确为 workdir_for_build。
- Online 根配置及 Web 资源构建成功。当前 Node/V8 的 esbuild-wasm 崩溃，`build-web-resources.sh` 改用 SHA-512 核验过的同版 0.28.2 Mac 原生 esbuild。
- CollaboraEditorSDK framework target 已建立，桥接代码和 Swift 模块已编译到链接阶段；引擎 ios-all-static-libs.list 未产生，不能把未链接框架用于交付。
- 资源模块的签名、越界路径、符号链接、未签额外文件、哈希/长度、缓存恢复、并发及真实 HTTPS 检查通过。318 个真实字体在 Mac 完成验签、安装、离线复验及 CoreText 注册；iPhone 引擎内表现未验证。
- 用户已开启 iPhone 网页检查器；Windows 握手成功，业务 Bundle 页面为空（业务 app 尚未安装）。设备连接成功不等于编辑保存验收。
- 两种独立 uni 宿主资源和 UTS Swift 已导出。真正 UTS 编译等待离线 SDK 的 Pod/Xcode 构建；CLI 的 uts-development-ios 扩展缺失不能当作编译成功。

### 独立 iOS 字体发布目录

`https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1/`

- ZIP 126069557 字节，SHA-256 `010748ee24bd58481f4134a9312e214e05c6a28ed2a8d7d3667ec7f9f54e480d`。
- manifest 40677 字节，SHA-256 `c175334c30a02017480bcdbb1e3777e280b151c56f5e6305b823eb9e441ff809`。
- 318 个字体，展开 185303212 字节。NotoColorEmoji.ttf 在 Mac CoreText 不受支持，保留随包，未纳入必需动态注册包。
- 服务器上传后核对哈希并原子移动到新目录；Windows HTTPS 清单下载哈希匹配。手机实际下载尚未验证。Android 目录未改动。
- 公钥配置在 bridge/CollaboraBuildConfig.json；私钥仅在仓库外受限目录。许可来源清单正在补齐，交付前必须完成。

### 接续顺序

1. 先查 engine-build-status.json，不重复启动构建。
2. 远端独立源码按顺序应用 patch-embedded-host.py、patch-save-barrier.py、patch-controller-lifecycle.py。本地上游用户工作树不改动。
3. 同步最新 bridge/runtime；引擎资源完成后 prepare-bundled-resources.py 生成资源 bundle，attach-framework-resources.rb 附加资源与公钥配置，build-framework.sh 完成真实链接。
4. integrate-business-host.rb 在新目录集成独立验收宿主，package-business-host.sh 本地签名打 IPA；不云打包。
5. Windows 安装后自动输入时间戳，保存、取回并核验输出及原件；按无修改、只读、修订作者、重复打开、离线缓存和上传路径矩阵记录证据。

保存候选已加入真实 Kit 输入屏障、快照落盘确认、保留工作副本、返回生命周期与加载失败处理，仍须真机验证。完整框架、业务 IPA 和设备端到端验收尚未完成。未修改 mdy-app、现用 Android 或原件；未提交/推送 Git。

## 早期历史记录（不代表当前状态）

## 已取得的证据

- Mac 独立源码目录：`~/collabora-build/src/online-6c172ae`。配置阶段已成功；引擎编译尚未成功。
- 规范构建文本换行时补充识别无扩展名 shebang 脚本，本轮修正 80 个文件，仅作用于 Mac 独立副本。
- 引擎两次启动均停在依赖下载阶段，未通过编译：Mac 代理连接成功但 TLS 返回 unexpected EOF。没有关闭 TLS 校验。
- 已启动 Linux 既有依赖缓存到 Mac 的传输，导入按固定源码 download.lst 的 SHA-256 核验；缺少的 cppunit 已在 Windows 从上游下载并核验。
- `resume-after-cache.py` 已在 Mac 后台运行，等待本次 fetch 计划所需文件全部通过核验，随后调用带磁盘保护的构建脚本。两小时未齐全则停止，不把传输完成当作编译成功。
- `ResourceDownloader.swift` 新增单次 HTTPS 下载、同源重定向约束、长度与 SHA-256 校验、取消与 URLSession 释放。iOS arm64 / iOS 15 / Swift 5 类型检查通过；未进行真实下载或设备执行验收。

## 恢复时首先检查

```sh
cat ~/collabora-build/logs/cache-resume-status.json
cat ~/collabora-build/logs/engine-build-status.json
tail -40 ~/collabora-build/logs/engine-build.log
pgrep -fl resume-after-cache
```

缓存状态 starting-build/build-finished 与引擎状态必须分别检查。重新启动前核实已有进程，避免重复编译。缓存传输在 Windows SCP 命令中进行；若连接中断，先查看缺失文件再补传，不覆盖业务工程。

## 尚未交付

安全 ZIP 安装及激活、原生引擎、ObjC++ 桥、UTS app-ios、业务入口、完整业务基座和 iPhone 编辑保存均未完成。本记录不是功能验收报告。没有改动 mdy-app 或现用 Android，没有提交或推送 Git。
