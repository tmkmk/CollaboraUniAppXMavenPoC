# iOS SDK 复建入口

本目录包含 iOS 候选源码、补丁及隔离构建脚本，不包含完整上游源码、DCloud 原生 SDK、工具链、证书或密钥。交付包中的 XCFramework 是既有构建产物；下述步骤是复建线索，执行前须根据目标环境审查脚本，不保证开箱即用。

## 外部前提

- macOS、Xcode 与 iOS SDK，以及匹配的 DCloud HBuilderX 和普通 uni-app / uni-app x 原生 SDK；宿主签名由集成方独立配置。
- 从 `https://gerrit.collaboraoffice.com/online` 取得固定提交 `6c172ae2c9ba34bdde6a773e81449e16a2e28a6e` 的完整源码及其所需 Engine 内容；本次归档摘要和依赖范围见 `../../docs/ios/RESOURCE_DELIVERY_VERIFICATION.md`。原始归档未包含在交付包中。
- GNU make、Node、Python、Ruby 与 xcodeproj 等工具及上游依赖；`Package.swift` 引用 ZIPFoundation 官方 0.9.19。审查脚本内构建根目录、代理、工具路径、应用标识和平台参数，按自己的环境调整；不要将凭据写入脚本或交付包。
- 确保足够磁盘空间。脚本针对独立 `~/collabora-build` 构建副本，拒绝覆盖的检查不代替备份和路径核验。

## 顺序

1. 核验并解压固定源码到独立构建目录，准备 `sdk-ios` 为本目录源码副本；按需参考 `prepare-engine-source.py` 和 `normalize-build-text.py`。导入的缓存须按上游 `download.lst` 校验。
2. 对隔离 Online 副本依次应用 `patch-embedded-host.py`、`patch-save-barrier.py`、`patch-readonly-session.py` 和 `patch-controller-lifecycle.py`；按脚本要求确认参数及工作目录。Web 的 `patch-web-host.py` 由 `build-web-resources.sh` 调用。
3. 审查并设置 `build-env.sh`、`configure-engine.sh`、`configure-online.sh`，完成 Engine 配置和构建；检查构建状态及 `ios-all-static-libs.list`。准备 Web 构建所需工具后执行 `build-web-resources.sh`。不要重复启动已运行的引擎构建。
4. 使用 `prepare-bundled-resources.py` 将完成的 iOS engine 资源与 `browser/dist` 放入新建的 `CollaboraResources.bundle`；保持词典和原生/HTML/JS 随签名包。签名字体是单独 HTTPS 数据制品，发布位置与公钥匹配要求见 `../../docs/ios/RESOURCE_DELIVERY_VERIFICATION.md`。
5. 用 `create-framework-project.rb` 为隔离上游工程创建 target，按 `attach-framework-resources.rb` 的路径要求准备资源及 `CollaboraBuildConfig.json`；执行 `build-framework.sh` 的 Debug 或 Release，再用 `package-framework.sh` 封装到新的输出目录。只包含 iOS 真机 arm64，最低 iOS 16.5。
6. 宿主分别按普通 uni-app 和 uni-app x 集成、签名并进行设备验收；构建或打包成功不代表功能通过。第三方许可证据和适用源码交付义务仍需逐项核对。

可参考 `scripts/` 下的字体发布及许可证据收集脚本。私钥应由发布环境安全提供，切勿复制到交付目录。

## uni-app x 离线宿主动态依赖

独立 uni-app x 离线宿主应从与宿主版本匹配的官方 SDK 嵌入所需动态 framework，并检查应用及已嵌入 framework 的递归 `@rpath` 依赖。`uni-plugin/scripts/ensure-x-kscrash.rb` 面向带验收标记的独立 Vapor 验收工程，从指定 SDK 目录嵌入官方 KSCrash；它依赖 Ruby 和 `xcodeproj`，不适用于任意业务工程直接运行。`uni-plugin/scripts/audit-x-framework-deps.py` 依赖 macOS `otool`，检查指定 app 与其已嵌入 framework 并报告缺失项；审查输出和 SDK 来源后由集成方补齐，直至没有缺项。它不复制依赖、不能证明运行成功，也不包含签名配置。

2026-11-18 的 uni-app x 2.5.25 验收候选已构建、签名且递归依赖检查未报告缺项；真机启动和功能以设备验收记录为准。
