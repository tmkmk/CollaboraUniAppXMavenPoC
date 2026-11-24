# Collabora Web 插件门面

此目录是可移植源包。将 `web-fallback.ts` 放入 `uni_modules/mac-collabora-editor/`，按普通 uni-app 或 uni-app x 分别选择 `pages/web-editor.vue` 或 `pages/web-editor.uvue` 放入同模块的 `pages/`，并在宿主 `pages.json` 注册 `uni_modules/mac-collabora-editor/pages/web-editor`。业务从共享门面导入 `editDocument` 或 `openDocument`；直接从原生 UTS 模块导入不会启用 Web 降级。

```ts
import { initialize, editDocument } from '@/uni_modules/mac-collabora-editor/web-fallback'

initialize({
  webBaseUrl: 'https://oo.gzjtjt.cn/collabora/',
  getWebAuthorization: async () => ({ bearer: await getBusinessToken(), tenantId: getTenantId() }),
  native: { editDocument: nativeEditDocument },
  prepareWebInput: prepareNamedLocalWordCopy
})

const path = await editDocument(address, 'edit', userName)
// 空串表示最终无修改；非空为本地导出路径，业务按既有流程上传并确认。
```

`initialize` 每次配置独立于三参数业务入口。`openDocument({fileAddress,mode,userName})` 调用同一流程，也接受原生选项中的 `filePath`、`readonly`、`revision`、`enableTrackChanges`；非空 `sourceUri` 明确拒绝。`prepareWebInput` 返回 `{path,name,cleanup?}`；`path` 应为 `uni.uploadFile` 可读且保留 `.doc` 或 `.docx` 后缀的本地副本。默认仅处理带有效后缀的 HTTPS、本地 `file://`、绝对路径及部分 uni 本地路径；Provider/FTP 不承诺直接支持。原件不得作为 Web 输出覆盖。

仅当原生适配器抛出完整的 `{phase:'pre-ready',fallbackEligible:true,nativeSessionClosed:true}` 时才启动 Web。原生启动状态未知、编辑已 ready、保存失败、取消均不自动切换。Web 错误含 `phase`、`fallbackEligible`、`nativeSessionClosed`、`webSessionClosed`；业务只有三个安全字段都为 `true` 时才能考虑独立的下一层降级。鉴权或权限失败、Web session 创建请求结果不明、Web 已建立编辑会话时不允许自动降级。原生进程崩溃无法在同进程捕获，需由业务另行设计重启恢复。

Web 文件先通过 `POST /collabora/api/v1/imports` 的 multipart `file` 导入，再通过 `POST /sessions` 建会话。业务 Bearer 只在内存及请求头中；页面路由仅携带内存 handoffId，session Bearer 不进入 URL。编辑页通过会话 Bearer 调 `finalize`、轮询 `result`，仅收到 `unchanged` 返回空串，或收到 `ready`、成功下载并 `ack` 后返回本地文件。失败保留会话并显示可重试错误。取消不会被当作可降级错误。

网页 shell 的保存按钮通过同域 HttpOnly 会话 Cookie 发起 `finalize`；宿主每两秒轮询 `result`，不依赖 WebView 消息即时到达。网页也可调用随包同域的 DCloud `uni.webView.postMessage({data:{type:'collabora-web-action',action:'finalize'|'cancel',sessionId}})` 更新宿主状态；页面另有原生保存控件。服务端必须实际提供最终保存屏障和持久导出，屏障不可用时应明确失败，不能当作保存成功。WebView 通信及保存闭环仍需真机验收。WebView 消息格式见 [DCloud uni-app x 文档](https://doc.dcloud.net.cn/uni-app-x/component/web-view)；`uni.uploadFile` 的 `files[].uri` 语义见 [DCloud 上传文档](https://doc.dcloud.net.cn/uni-app-x/api/upload-file.html)。

有效作者的 `review` 必须在服务端确认 TrackChanges 后开放；初始化不可用时返回明确失败，不能把普通编辑误报为修订。空作者降级 `edit`。`view` 由 WOPI 服务端只读权限约束，仍需实际客户端验证。客户端 `ack` 表示文件已保存至本地并携带服务端摘要，尚未重算本地 SHA-256，端到端内容一致性须另行验证。
