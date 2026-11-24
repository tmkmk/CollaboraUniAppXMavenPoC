# iOS UTS 适配候选

此目录是 Collabora 0.1.14 的 iOS 候选插件源码，本身不附带二进制；完整交付 ZIP 包含已逐文件校验的 r3 Debug/Release device-only XCFramework。独立普通 uni-app 与 uni-app x 宿主均已使用真实框架完成链接、签名和真机编辑保存验收。最新 classic 18 验证公开 `openDocument(options)` 的完整对象参数与 HTTPS 输入、无修改空路径，以及非空 UNO 参数真实修改；最新 x 2.5.35 以本轮 UTS 源编辑保存并取回 DOCX，首段输入 `22:06:42` 与原件不变均已核对。review/view/上传已有逐项真机证据，仍未覆盖的边界见 [API 合同](../../../docs/ios/API_CONTRACT.md) 与 [设备验收记录](../../../docs/ios/DEVICE_ACCEPTANCE.md)。

动态资源前缀目前仅用于下载并注册 318 个字体文件；原生引擎、桥接、JS、HTML、词典与 NotoColorEmoji 随签名应用包交付，资源前缀不更新这些组件。

## 业务接入摘要

1. 仅面向 iOS 16.5 及以上真机 arm64；普通 uni-app 与 uni-app x 分别编译对应的 UTS 宿主，嵌入完整的 `CollaboraEditorSDK.xcframework` 并签名。
2. 业务启动时调用 `configureCollaboraResources(httpsFontBaseUrl)` 一次，提供 HTTPS 字体资源前缀；插件不内置域名。需要进度或失败详情时，从插件订阅 `onEngineProgress` 与 `onEditorEvent`。
3. 调用唯一三参数业务入口 `editDocument(fileAddress, 'view' | 'edit' | 'review', userName)`，等待 `Promise<string>`。返回 `''` 表示没有最终内容修改；非空值是已确认保存的本地绝对路径，可直接用于 `uni.uploadFile` 的 `files.uri`。普通 uni-app 可由 `utils/collabora-editor.ts` 转发，uni-app x 可直接从 UTS 插件导入。

## 安装

1. 将 `uni_modules/mac-collabora-editor` 复制到普通 uni-app 或 uni-app x 工程的 `uni_modules/`。保留 `package.json`、`utssdk/interface.uts`、`utssdk/app-ios/index.uts` 和 `utssdk/app-ios/config.json`。
2. 取得本 SDK r3 候选导出的完整 `CollaboraEditorSDK.xcframework`，放入该模块的 `utssdk/app-ios/Frameworks/CollaboraEditorSDK.xcframework`。r3 已完成 Debug/Release framework 构建、逐文件 SHA/size 核对及上述真机闭环；尚未覆盖的边界见 API 合同。框架必须包含真机 arm64 Swift Module、二进制与所需引擎资源；不能用只有头文件或 Swift 接口的占位框架。
3. 插件 `config.json` 设置 `deploymentTarget: 16.5`；宿主 iOS 最低版本也须至少 16.5。按项目类型完成 HBuilderX/原生 SDK 的 UTS 插件编译、框架嵌入与签名。普通 uni-app 与 uni-app x 分别验证，资源导出成功不等于原生链接成功。
4. 业务层提供 HTTPS 引擎数据资源前缀。插件不内置业务域名或 ATS 放行规则。若文档使用 HTTP，宿主须按实际域名设置 ATS。

`config.json` 的 `frameworks` 字段用于依赖的 **iOS 系统库**，此处不填写 `CollaboraEditorSDK`；第三方 XCFramework 由 `Frameworks/` 目录提供。依据：[DCloud UTS 插件目录与 iOS 配置](https://doc.dcloud.net.cn/uni-app-x/plugin/uts-plugin.html)、[uni-app x 原生 SDK 的 UTS 插件接入](https://doc.dcloud.net.cn/uni-app-x/native/use/iosuts.html)。

独立 uni-app x 验收宿主为页面的 `uni.uploadFile` 编入 DCloud 官方 `uni-network` 模块；业务宿主仍需依据实际使用的 DCloud 模块配置并编译自己的基座。`sdk/ios/scripts/prepare-uniappx-frameworks.rb` 只复现此独立验收宿主，不能替代通用业务工程的原生模块配置。classic 18 已从外部 JS 调用公开 `openDocument(options)`，以完整 options 和 HTTPS 文档打开、收到 `ready`，无修改关闭返回空路径；同轮带非空参数的 UNO 命令完成保存，取回 DOCX 首段为 `UNO-PAYLOAD`。x 2.5.35 已以最新 UTS 源完成 arm64 编译、签名及真机编辑保存 smoke。

## 调用

普通 uni-app 可复制本目录的 `utils/collabora-editor.ts` 作为业务转发入口，该文件只导出三参数 `editDocument`；资源配置、初始化、进度与事件等低层能力仍直接从插件导入。uni-app x 直接从 `@/uni_modules/mac-collabora-editor` 导入。进入页面时配置资源并订阅进度，退出页面时注销监听：

```ts
import { editDocument } from '@/utils/collabora-editor'
import { configureCollaboraResources, onEngineProgress, offEngineProgress } from '@/uni_modules/mac-collabora-editor'

configureCollaboraResources('https://<your-resource-host>/collabora-data/')
const progressId = onEngineProgress((progress) => {
  console.log(progress.phase, progress.percent, progress.message)
})

try {
  const output = await editDocument(documentAddress, 'review', currentUserName)
  if (output.length > 0) {
    // output 是经保存确认的本地绝对路径，可直接用于 files.uri。
    uni.uploadFile({
      url: uploadUrl,
      files: [{ name: 'file', uri: output }],
      success: (response) => console.log('上传响应', response.statusCode, response.data),
      fail: (error) => console.error('上传失败', error)
    })
  }
  // 空串表示文档最终未修改。
} finally {
  offEngineProgress(progressId)
}
```

`editDocument(path, mode, userName): Promise<string>` 的 `mode` 为 `view`、`edit` 或 `review`；`review` 作者为空时降级为 `edit`。初始化、打开及不可恢复的关闭错误会拒绝 Promise；一次保存失败会发 `saveCompleted(success=false)`、在编辑器显示提示并保留会话，Promise 继续等待用户重试或最终退出。低层调用方可用 `onEditorEvent` 立即接收失败详情，退出仍有未保存内容时 Promise 拒绝，不能返回旧副本。`ftp://`、`ftps://`、`sftp://` 均不支持。低层命令和事件、输入路径、输出与错误语义见 [API 合同](../../../docs/ios/API_CONTRACT.md)。独立验收宿主与构建命令见 [scripts/README.md](scripts/README.md)。
