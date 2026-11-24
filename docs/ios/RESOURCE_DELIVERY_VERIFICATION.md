# iOS 资源交付验证记录

记录日期：2026-11-18。本文记录本次构建、Mac 验证及 iPhone 分阶段证据；设备已完成动态字体初始化；classic 宿主的测试 DOC 和 DOCX 编辑保存已有阶段性证据，详见设备验收记录。

## 动态字体资源

- 引擎标识：`ios-6c172ae-embedded-v1`；Web 标识：`ios-web-6c172ae-v1`；资源版本：`ios-data-v1`。
- 资源地址：`https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1/`，包含原始字节签名的 `manifest.json`、64 字节 `manifest.sig` 和字体 ZIP。
- 清单：40,677 字节，SHA-256：`c175334c30a02017480bcdbb1e3777e280b151c56f5e6305b823eb9e441ff809`。
- ZIP：126,069,557 字节，SHA-256：`010748ee24bd58481f4134a9312e214e05c6a28ed2a8d7d3667ec7f9f54e480d`；共 318 个字体，展开 185,303,212 字节。
- 下载资源仅包含白名单字体。引擎、编辑器 HTML/JavaScript 和其他执行逻辑随应用发布。词典保留随包，尚未验证将下载词典目录接入引擎。
- 上游 `NotoColorEmoji.ttf` 在本次 Mac CoreText 注册时报不支持格式，因此未纳入下载包，仍随资源 bundle 保留；其 iOS 行为待验证。
- 清单签名使用 Ed25519，应用配置只包含公钥和允许的 `fonts/truetype` 挂载路径；私钥保存在仓库外的受限目录，不随资源发布。

## Mac 验证

在独立 Mac 构建目录，以真实部署地址和系统默认 TLS 信任执行 `testDeployedResourceServiceWhenEnabled`。测试完成清单及签名下载、验签、下载 ZIP、大小和哈希校验、逐文件验证、安装、318 个字体的 CoreText 注册和离线缓存复验，最新一次耗时 18.941 秒，1 项通过。该测试不等同 iPhone 真机或引擎加载验证。

本地资源测试还覆盖签名错误、ZIP 路径穿越、符号链接、重复路径、哈希和长度错误、缓存额外文件、安装失败保留旧缓存、激活记录中断恢复、并发缓存初始化以及真实 HTTPS 下载和取消。发布脚本生成的测试签名包也由 Swift 验签和安装。执行完整资源测试时，按环境变量启用真实包和网络项；未配置的外部服务项会跳过。

门面以实际 `CENativeEngine.h` 和 Objective-C 测试桩编译，3 项测试覆盖文档地址/文件头/大小、已确认保存后编辑并撤销的稳定副本导出，以及保存失败后的返回处理。测试桩不代表真实原生引擎保存验收。

## 随包资源与框架

历史首版：Mac 上游引擎构建成功后生成 `CollaboraResources.bundle`。当时清单含 5,706 个文件、合计 295,993,875 字节；资源清单 SHA-256：

`519474e156f2c971b1a147b08c2e19deeb74ea687096345d8c7950f6b8cf7951`

原始 bundle 及 Debug、Release framework 内的 bundle 均逐文件复算大小和 SHA-256，并核对文件集合；三份清单哈希一致。bundle 的 `share/fonts/truetype` 仅保留 `NotoColorEmoji.ttf`。`rc` 和 `fundamentalrc` 已替换硬编码的 `APP_DATA_DIR`，classic 宿主随后已在设备完成引擎启动。

Debug 和 Release framework 已构建成功；两者 arm64 public swiftinterface 均未暴露 `CollaboraRuntimeManager` 或 `ZIPFoundation` 模块依赖。这是框架编译和静态检查证据，不代表安装包、真机或功能验收。

## 许可证据

本次字体许可证据位于 Mac 交付目录 `~/collabora-build/artifacts/ios-data-v1-notices/`，与已签资源包分离。目录包含逐字体 SHA-256 来源映射、原始许可证据和补充来源 URL。OpenSymbol 的上游源文件、版权声明和多份上游 COPYING 文件均已保留；其具体适用条款和分发条件仍需审核，不能将其简化为已确认的单一许可。

## 待验证

1. iPhone 首次联网下载已完成；断网后缓存复用、资源损坏后的恢复和存储不足处理仍待验证。
2. iOS 上实际字体注册和引擎读取，包括中文显示、字体回退和表情显示。
3. classic 与 uni-app x 的测试 DOCX 编辑保存、修订作者及输出上传已有阶段性证据；撤销、失败注入和会话恢复等边界仍待验证。
4. OpenSymbol 字体许可与分发条件；不同设备及宿主的 UTS、签名安装和生命周期行为。

## 后续修复与边界

- 同版本缓存损坏时，新下载包通过验证后，将原目录移入插件资源目录下的 `.quarantine/<UUID>`，再安装新副本；原目录被保留，提交失败时尽力回滚。不同内容但完整有效的同版本仍拒绝覆盖。已用 Mac 夹具验证损坏副本保留和重新安装，设备断电及真实磁盘耗尽场景尚未验证。
- 无扩展名的 HTTP(S) 地址在限额下载后，按实际容器识别 Word：DOCX 检查 ZIP 条目元数据，DOC 通过有界 FAT/DIFAT 和目录链寻找 `WordDocument` 流；不会使用服务端文件名作为本地路径。合成跨目录扇区 Word 和非 Word 夹具通过，真实无后缀文档 URL 和 iPhone 尚未验证。带 `.doc`/`.docx` 扩展名的既有流程保持不变。
- 若原生引擎启动已进入 `_failed` 状态，当前实现需要重启应用进程才能重试；单纯资源下载失败可在同进程重试。

## iPhone 首次实测进展

2026-11-18，iPhone10,3、iOS 16.7.16 上的 classic 验收宿主已下载字体资源并进入安装阶段，但 CoreText 字体注册失败，提示“字体注册不成功”；当时的错误未包含具体字体名或系统错误码，因此尚不能确定原因，编辑器也尚未打开。随后资源模块增加了字体相对路径、CoreText 错误域/错误码和经脱敏的 userInfo，相关 Mac 错误诊断测试通过；待新包在同一设备复测后判定具体原因。

设备诊断确认 NotoSansMyanmar-Bold.ttf 及 NotoSansBatak-Regular.ttf 存在 CoreText 305 同名冲突。仅对 CoreText 105/305，现逐个核对实际返回的 PostScript 名称与签名字体描述符完全相同，记录已解析字体 URL（不可得时记 unknown）；其他错误统一汇总并回滚。Mac 上已验证精确匹配、fallback 拒绝、多字体集合和失败回滚。


2026-11-18 后续设备实测：上述字体修复版在 iPhone10,3、iOS 16.7.16 上已完成字体初始化并进入 Collabora 编辑器，验收截图可见测试 DOCX 正文及中文。该结果证明首次字体注册阻塞已越过；其后 classic 测试 DOC 和 DOCX 已完成编辑保存，classic 与 uni-app x 测试输出上传也已有实际证据；离线重启仍待验收。

### iOS 输入队列屏障资源补丁

在隔离的固定上游构建源码执行 `python3 sdk/ios/scripts/patch-web-host.py <online源码根目录>`，再运行 Web 构建，最后以 `prepare-bundled-resources.py` 将该次 `browser/dist` 与已完成的 iOS engine 资源生成新的 `CollaboraResources.bundle`。现有产物不得原位覆盖。补丁提供 `globalThis.collaboraInputBarrier.flush()` 和 `isSettled()`；输入法合成中或 socket 未连接时返回 false，后者还检查输入队列、在途项及撤销状态。上游 inFlight 具有超时释放机制，因此该检查本身不是引擎提交确认，仍须等待 Kit 保存屏障回执。

2026-11-18 在 Mac 构建副本增量构建成功，TypeScript strict 488 文件通过；压缩 bundle 中桥接函数经 Node 桩检查正常、输入法合成、未完成队列和断连状态。该输入屏障版本现保留于 `~/collabora-build/artifacts/CollaboraResources.pre-mobile-socket.bundle`，5706 文件、296103740 字节；`resource-inventory.json` SHA-256 为 `ca190e828f3dc9735040214e9df24b9240562303b1fef137def010d69535b98f`，逐文件大小和哈希检查通过。此结果不等于真机保存验收。

### MobileSocket 修复后的交付资源与许可材料

历史 MobileSocket 版本曾切换至 `~/collabora-build/artifacts/CollaboraResources.bundle`；当时 `resource-inventory.json` SHA-256 为 `389480339ff7d8847e189c18544d12ccc94cd54809d0d328bb73a615c80e1a5f`。此前输入屏障版本保留为 `~/collabora-build/artifacts/CollaboraResources.pre-mobile-socket.bundle`；更早版本保留为 `~/collabora-build/artifacts/CollaboraResources.pre-input-barrier.bundle`。Debug、Release framework 内资源清单已由构建负责人核对为相同哈希。该历史版本的固定路径与哈希曾核验；当前版本见后文。

最终打包交付时，除经过验签安装的字体数据包及其 `manifest.json`、`manifest.sig` 外，应完整附带独立的 `~/collabora-build/artifacts/ios-data-v1-notices/` 目录（当前 66 个文件、约 2.3 MiB），包括 `NOTICE.md`、`font-license-evidence.json`、`embedded-font-metadata.json`、`supplemental-license-mapping.json`、`opensymbol-source-evidence.json` 及全部原始和补充许可证文件，保留目录结构与署名。该证据目录已独立部署于 `https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1-notices/`；本次仅核对本地文件存在，没有重新部署或复验服务。原始 NOTICE 中列出的 13 项属于首次匹配结果，后续补充 12 项原文和 OpenSymbol 上游原始资料；OpenSymbol 的具体许可组合及分发条件仍需审核，不能据此宣称法律审核完成。

### DOC 格式独立验收样本

使用 Windows 现有 LibreOffice 将新建的无个人数据中文验收文案导出为 `MS Word 97`，文件为 `build/ios/ios-acceptance-doc-fixture/ios-acceptance.doc`。Mac `file` 识别为 Composite Document File V2，字节检查 CFB 魔数 `d0cf11e0a1b11ae1` 和 `WordDocument` 目录名；并非 RTF。样本长度 9216 字节，SHA-256 为 `d212a56b850eb07b64d330beeb98affe2e28ff027b839b5d8cf87f77ce626494`。按授权以独占创建方式部署到 `https://gjy.gzjtjt.cn/appsource/ios/acceptance/ios-acceptance-d212a56b.doc`，HTTPS 实际重取后的长度与哈希一致。该段为样本生成及传输证据；后续 classic 宿主已完成此 DOC 的真机编辑保存和取回，详见设备验收记录。

### 当前只读界面资源和源码获取边界

只读界面修复后的资源 bundle 已由主构建切换到 `~/collabora-build/artifacts/CollaboraResources.bundle`，其资源清单 SHA-256 为 `a63e426e3d6addfa3c5203f8a8e86bcd032b39afa4334c7eb403ee712b736377`；上文 MobileSocket 版本的固定路径是历史状态。该次 Web 构建日志为 `~/collabora-build/logs/web-readonly-ui-build.log`，独立资源包 5706 文件已逐项核验。Debug framework 构建通过，Release 和设备回归以实际构建及验收记录为准。

固定上游 Online 源版本为 `6c172ae2c9ba34bdde6a773e81449e16a2e28a6e`，来源仓库 `https://gerrit.collaboraoffice.com/online`；此次独立构建归档位于 Mac `~/collabora-build/downloads/upstream-6c172ae.tar.gz`，SHA-256 `a88c150906694ee73407abfa16b32317aaab45b68dce9758e8b8eab3d44089ff`。交付包不包含该上游归档，集成方需要另行取得并核对确切源码归档及适用依赖；Mac 本地路径并不是外部下载地址。`sdk/ios/scripts/` 内交付相关补丁脚本、`sdk/ios/CollaboraEditorBridge/` 和 `sdk/ios/CollaboraRuntimeManager/` 为本次候选源码；具体补丁顺序参考 `API_CONTRACT.md`，Web 另执行 `patch-web-host.py`。构建源码取得途径及完整第三方依赖、许可证和相应源码交付仍需核对，不能以现有证据目录宣称合规审核完成。

### r3 交付候选体积

Windows 对 r3 两种配置的 XCFramework 文件集合核验结果：Debug 为 5,720 个文件、合计 515,446,865 字节；Release 为 5,720 个文件、合计 505,716,582 字节。两种配置打包的归档 SHA-256 为 `7058dd1dfc70379ab2bb165b1ac3ef2e02014ea4086a32698781a2a62297eddb`。上述字节数是框架内文件未压缩大小，不是 IPA 下载大小或设备安装占用。

可动态下载的签名字体包展开后为 185,303,212 字节；其 ZIP 为 126,069,557 字节。引擎、桥接和 Web JS/HTML 随应用签名包，词典及 `NotoColorEmoji.ttf` 也保留随包，不能把这些内容计为按需下载。实际设备空间还受应用、缓存、解包暂存及系统计量方式影响，须以设备实测为准。

### 交付包复建入口

交付白名单包含 `sdk/ios/Package.swift`、资源模块及其 SwiftPM 测试目标源文件、桥接源码、固定上游补丁、引擎和 Web 配置/构建、框架工程及资源打包脚本。`Package.swift` 指定 ZIPFoundation 官方仓库精确版本 0.9.19。脚本使用本次隔离 Mac 目录布局和工具路径，集成方须核对并按环境配置；这些入口不包含完整上游源码、DCloud SDK、工具链或全部外部依赖，也不包含证书和私钥。必要的源码获取和第三方许可义务仍须独立核对。

动态字体 `manifest.json`、`manifest.sig` 和 ZIP 是单独发布制品，位置见本文「动态字体资源」；它们不由 SDK 交付 ZIP 自动复制，宿主须配置相应 HTTPS 前缀，且 framework 中的公钥、挂载与构建标识必须匹配已发布清单。

### uni-app x 与公开接口设备进展

uni-app x 2.5.27 在 iPhone 实际验证 DOCX 编辑保存、view 只读及强制写入拒绝和空串返回、review 指定作者 `Acceptance` 的 `w:ins`，以及 review 无输入返回空串。2.5.29 补齐 `uni-network` 后实际上传返回 HTTP 200，服务端文件 SHA-256 `06abb9561f82072d01e94f4a41384491d2c83e872a2547fc5f956e6b31d68b01` 与设备输出一致，内容含 `21:29:05` 时间戳。classic 13 的公开 insert/save/replace/close 已验证；classic 17 的四组 UNO 参数均取得 requestId 和 commandDispatched；实际执行首次输入并保存、再次输入后撤销并关闭，返回非空副本，取回内容仅保留首次输入。classic 18（2.5.34）已用公开 openDocument 完整 options 和 HTTPS 地址实机打开至 ready，未修改关闭返回 success=true、outputPath 为空；UTS 自行准备副本，未使用验收私有准备接口。

以上不替代真实键盘和输入法组合、Files/iCloud Provider、失败注入、手机离线缓存及恢复等场景的设备验收。
classic 17 保存后撤销的取回 DOCX SHA-256 为 `627d814b950a50e87a3cfafe1c8e76ef1c1e71205dd56de9e3347767b143ed4d`；验证序列为 `FIRSTMARK`、保存成功、输入 `SECOND`、撤销、关闭，取回内容仅包含 `FIRSTMARK`。四组 UNO 参数的事件证明通过桥接，不单独证明各 UNO 命令的业务效果。

### Windows 动态资源部署副本

已从现有 HTTPS 服务只读下载发布文件至 `build/ios/delivery-resources/engine-0.1.14-data-v1/`，未重新生成签名或发布。`manifest.json` 为 40,677 字节，SHA-256 `c175334c30a02017480bcdbb1e3777e280b151c56f5e6305b823eb9e441ff809`；`manifest.sig` 为 64 字节，SHA-256 `81f2a0e950078be269d76e0a9f8fbb61b6c16ed72002694194a2c5bab7bfe063`；字体 ZIP 为 126,069,557 字节，SHA-256 `010748ee24bd58481f4134a9312e214e05c6a28ed2a8d7d3667ec7f9f54e480d`。已用 framework 配置的公钥验签并核对清单引用的包名、长度和哈希。

同级 `engine-0.1.14-data-v1-deploy.zip` 为 126,110,746 字节，SHA-256 `7f9c03abd52d5863690b71bbaacbbfac36e09b4846aa393f7b6c598c8de8ee23`；仅包含上述三个根目录文件，逐成员哈希一致，可解压到资源前缀目录。该包独立于 SDK 交付 ZIP。
uni-app x 2.5.35 最终三参数冒烟已在 iPhone 通过：通过 WebKit 输入 `22:06:42`，保存取回的 DOCX 首段匹配，输出 SHA-256 为 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`；HTTPS 原件 SHA-256 仍为 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`。WebKit 输入证据不等同真实键盘和输入法验收。