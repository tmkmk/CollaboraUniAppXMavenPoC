# 独立 iOS 验收宿主

先用 HBuilderX CLI 创建空的 uni-app Vue3、uni-app x 项目；候选目录固定在 `~/collabora-build/uts-check`，不写入业务仓库。然后在 Mac 运行：

```bash
python3 prepare-acceptance-host.py \
  --uniapp ~/collabora-build/uts-check/collabora-uniapp-ios \
  --uniappx ~/collabora-build/uts-check/collabora-uniappx-ios \
  --framework /absolute/path/CollaboraEditorSDK.xcframework
source ~/collabora-build/build-env.sh
"$HBUILDERX_CLI" compile app-ios --project ~/collabora-build/uts-check/collabora-uniapp-ios --uni_module mac-collabora-editor
"$HBUILDERX_CLI" compile app-ios --project ~/collabora-build/uts-check/collabora-uniappx-ios --uni_module mac-collabora-editor
"$HBUILDERX_CLI" publish app-ios --type appResource --project ~/collabora-build/uts-check/collabora-uniapp-ios
"$HBUILDERX_CLI" publish app-ios --type appResource --project ~/collabora-build/uts-check/collabora-uniappx-ios
```

`--framework` 缺失时只准备宿主，不能据资源导出结果宣称 UTS 原生编译通过。CLI 即便打印“导出失败”也可能返回退出码 0，须核对输出文本。AppID 为 `__UNI__F0C9ECB`，原生 Bundle ID 与签名由集成方配置。验收页预填当前业务 HTTPS 资源前缀与独立测试 DOCX，仍由页面调用 `configureCollaboraResources` 注入插件；可在页面改填其他前缀与文档。测试 DOCX 的源 SHA-256 为 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`，验收后应确认源文件不变。点击页面上的查看、编辑或修订按钮选择模式，再打开并等待最终返回。宿主专用 `collabora-acceptance-only` Swift 模块只接受插件 exports 下的 DOC/DOCX，复制到 Documents 的唯一文件名以供 house_arrest 读取；原返回路径与源文档均不改变。此模块不随正式插件交付。

经典 uni-app 每次重新导出后，应同时同步 `unpackage/resources/__UNI__F0C9ECB/` 到独立宿主 `HBuilder-Hello/HBuilder-Hello/Pandora/apps/__UNI__F0C9ECB/`，以及 `unpackage/resources/uni_modules/mac-collabora-editor/utssdk/app-ios/src/` 到 `HBuilder-Hello/UTSPlugins/mac-collabora-editor/app-ios/src/`，再运行 `verify-classic-resources.py --export <unpackage/resources> --host <classic-acceptance-host>`。脚本逐文件核对这两组导出内容的 SHA-256；宿主分配版本号会改变 `www/manifest.json`，因此仅比较该文件除 `version` 外的 JSON 内容。脚本还拒绝旧 `UnoArguments` 桥接元数据；这一步须在宿主打包前通过。只更新 Swift 而保留旧 `app-service.js` 会让 JS 到 UTS 的参数签名不一致。

上传验收时，在页面输入测试接收端的 HTTPS 地址。只有 `editDocument` 返回非空路径后，三个上传按钮才可用；它们分别构造编码的 `file://` URL、解码的 `file://` URL、解码绝对路径作为 `uni.uploadFile({ url, files: [{ name: 'file', uri }] })` 的 `uri`，页面显示本次路径、HTTP 状态和服务端响应。这是同一输出文件的兼容诊断，不会复制文件。地址不预填、不写入插件；服务端须由验收方控制，校验收到的内容与设备导出的文件一致，并单独确认输入原件未改变。classic 09 真机以同一文件验证：包含 `%20` 的 URL 发出空 multipart，解码 URL 和绝对路径均 HTTP 200，服务端 SHA-256 与设备导出一致。classic 10 已将三参数入口原样返回的绝对路径直接上传，HTTP 200 且服务端 SHA-256 与设备输出一致。

经典 uni-app 验收页另有“低层诊断序列”输入框，只用于验收，不进入正式插件。打开前可输入 JSON 数组，例如 `[{"delayMs":1000,"action":"saveDocument"},{"delayMs":1000,"action":"insertText","value":"验收文字"},{"delayMs":1000,"action":"executeUnoCommand","command":".uno:Undo"},{"delayMs":1000,"action":"closeDocument"}]`。每个 `delayMs` 是上一动作后的等待毫秒数；仅支持 `saveDocument`、`insertText`、`replaceText`、`executeUnoCommand`、`closeDocument`，最多 12 步、单步至多 30 秒、合计至多 120 秒。页面在真实 `ready` 事件后逐步调用低层 API，记录调用得到的 `requestId` 和原始 `onEditorEvent` 事件；调用返回仅表示命令已提交，成功与否以对应事件为准。页面关闭或打开失败时清除未执行的定时器与监听器。此序列可以只放一次保存，随后由 WebInspector 手动输入并观察 `saveCompleted`，避免把定时调用视作保存成功。

`executeUnoCommand` 诊断步骤可选 `callVariant`：`commandOnly` 只传命令、`commandArgs` 传命令和对象、`argsForce` 另传 `true`，默认传三个参数并按 `force` 字段取值。这用于隔离 DCloud JS/UTS 参数反射问题；classic 17 已在真机确认四组均取得请求 ID 和 `commandDispatched`。同包再通过实际保存文件确认 Undo 把 SECOND 撤销而保留 FIRSTMARK。独立页面还有“低层 openDocument 对象参数验收”按钮：先调用公开 `initializeEngine`，再直接将页面 HTTPS 文档地址与完整 options 传给插件公开 `openDocument`；工作副本由该公开入口自行准备，事件须以真机日志判断。

uni-app x 独立验收宿主用 `ensure-x-autostart.py` 仅对其原生 `ViewController.swift` 加一次性入口，在首屏出现后调用原按钮的 `openUniAppX()`；正式 SDK 不包含此行为。验收页启动时读取自身沙盒 `Documents/collabora-acceptance-scenario.json`，不存在则用页面默认 edit 场景。示例：

```json
{"mode":"review","author":"Acceptance","document":"https://example.invalid/acceptance.docx","uploadUrl":"https://example.invalid/receive"}
```

场景文件必须是最大 4096 字节的普通 JSON 对象，只允许 `mode`（`view`/`edit`/`review`）、`author`、`document`、`uploadUrl` 四个字符串字段；文档限 HTTPS 或本应用沙盒内的 `file://` DOC/DOCX，上传地址限 HTTPS。非法文件会记录错误且不打开编辑器。结束后写入 `Documents/collabora-acceptance-result.json`，包含 `stage`、`mode`、`output`、`diagnostic`、`error`、`uploadStatus`；有非空输出且配置了上传地址时，验收页使用三参数返回的绝对路径调用真实 `uni.uploadFile`。此配置和记录只用于独立宿主，可由 house_arrest 读取，不进入插件公开 API。自动进入页面并不代表编辑器自动保存或关闭；编辑器内的真实操作仍需设备验收。
