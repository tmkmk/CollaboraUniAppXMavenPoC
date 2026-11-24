# Collabora 编辑器 iOS UTS 插件（0.1.14 候选）

将整个 `mac-collabora-editor` 目录放入宿主 `uni_modules/`，再将完整交付 ZIP 中的 r3 `CollaboraEditorSDK.xcframework` 放入 `utssdk/app-ios/Frameworks/`；此源码目录本身不附带二进制。`utssdk/app-ios/config.json` 要求 iOS 16.5，宿主最低版本也需不低于 16.5。普通 uni-app 最新 classic 18 真机验证公开低层 `openDocument(options)` 完整对象参数与 HTTPS 输入、无修改空路径和非空 UNO 参数真实修改；uni-app x 最新 2.5.35 以本轮 UTS 源真机编辑、保存、返回并取回 DOCX，首段输入 `22:06:42`，原件 SHA 不变。review/view/上传的先前实测范围及未覆盖场景见候选包的 `docs/ios/API_CONTRACT.md` 与 `docs/ios/DEVICE_ACCEPTANCE.md`。业务宿主需按 DCloud SDK 配置实际使用的原生模块，独立验收宿主为上传另行编入官方 `uni-network`。

```ts
import { configureCollaboraResources, editDocument } from '@/uni_modules/mac-collabora-editor'

configureCollaboraResources('https://<your-resource-host>/collabora-data/')
const savedPath = await editDocument(documentAddress, 'edit', userName)
if (savedPath.length > 0) {
  uni.uploadFile({
    url: uploadUrl,
    files: [{ name: 'file', uri: savedPath }],
    success: (response) => console.log('上传响应', response.statusCode, response.data),
    fail: (error) => console.error('上传失败', error)
  })
}
```

`editDocument` 支持 `view`、`edit`、`review`；未修改返回空串，确认保存后返回应用沙箱内的绝对路径。低层 `returned.outputPath` 保留原生 `file://` URL。公开低层 `openDocument(options)` 会为受支持地址自行准备可写会话副本；classic 18 已以完整 options 和 HTTPS 文档从外部 JS 打开，收到 `ready`，无修改关闭返回空路径。初始化或打开失败会拒绝 Promise；保存失败发 `saveCompleted(success=false)`、提示用户并保留编辑会话供重试，退出时仍有未保存内容才拒绝。低层调用方可用 `onEditorEvent` 立即获知保存失败。资源前缀由业务层提供。完整安装与 API 说明见候选包外层 `README.md` 和 `docs/ios/API_CONTRACT.md`。
