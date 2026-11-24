# Collabora Web gateway PoC

当前为隔离开发代码，不可作为生产服务部署。Node >=20，`pnpm install --frozen-lockfile`；`busboy` 1.6.0 固定。仅支持单进程、单本地文件系统，进程互斥文件在异常终止后须由运维确认进程已结束后手工清理；禁止多个机器共享目录。版本文件和锁状态同步写盘，保留旧版本；尚无数据库事务、自动过期回收、配额或备份恢复方案。

需配置 `OFFICE_DATA_DIR`、`OFFICE_PUBLIC_ORIGIN`（完整 HTTPS origin）、`OFFICE_DISCOVERY_URL`（同源 `/collabora/hosting/discovery`）、`OFFICE_JWT_ISSUER`、`OFFICE_ACTIVE_KID`、`OFFICE_ACTIVE_KEY`（至少 32 字节，秘密只从环境或安全注入来源），可选 `OFFICE_PREVIOUS_KID`/`OFFICE_PREVIOUS_KEY`、`OFFICE_SESSION_TTL_SECONDS`、`OFFICE_BIND`、`OFFICE_PORT`。签名密钥不得进入客户端、仓库或日志。JWT 为 HS256，aud `collabora-web`，须有 sub、tenantId、exp、jti 和 scope `office:edit`。`issue-test-ticket.js` 仅供隔离验证，生产不应暴露签发接口。

可选 `OFFICE_AUTH_MODE=profile`、`OFFICE_PROFILE_URL` 指向固定 HTTPS `/admin-api/system/user/profile/get`。身份分区必须使用以下一种方式：

- 已核实的单租户部署：设置 `OFFICE_PROFILE_FIXED_TENANT_ID`，网关仅接受与此值一致的请求，并使用服务端固定值建立会话。它不代表 profile 返回了令牌租户；不得用于未经核验的多租户服务。
- 多租户 profile：必须设置 `OFFICE_PROFILE_TENANT_FILTER_CONFIRMED=true`，且基于目标 OA 运行环境实际启用租户过滤并验证跨租户拒绝。profile 响应不含 tenantId，未验证前不可启用。

2026-11-19 已核验当前 OA 实际 JAR 关闭多租户过滤，生效 SSO 配置仅允许租户 1，因此当前使用固定身份域 `1`，没有启用多租户确认开关。真实 OA 会话导入与创建返回 201，错误租户返回 401。重定向拒绝并设超时；无需输出或保存业务 Bearer。未来启用多租户须改为可信 token introspection，或重新验证严格租户过滤。

`POST /collabora/api/v1/imports` 接收单个 multipart 文件字段 `file`（最大 100 MiB）；`POST /collabora/api/v1/sessions` 接受 `{importId,mode,userName}`，响应会话 bearer 与一次性 editorUrl；后续 `/collabora/api/v1/sessions/{id}`、`/result`、`/finalize` 使用会话 bearer。editorUrl 的片段包含一次性票据，页面立即擦除并兑换为 `/collabora/app/` 路径下 HttpOnly/Secure/SameSite cookie。WOPI 使用独立文件范围令牌；`/collabora/wopi/files/{id}` 与 `/contents` 实现检查、读、锁和版本写入。上传、保存先写新文件并 fsync/rename 后更新版本指针；当前实际实现限单进程，不可用于多节点。

当前为隔离验收实现，不能用于生产数据。固定镜像的输入队列补丁、输入冻结、修改状态快照和 ExtendedData 匹配的 WOPI 持久版本共同参与结果确认；已在真实 CODE 浏览器中验证 edit 输入与保存，IME、零时延状态通知及失败恢复仍需验证。无修改判断使用冻结初始化后安装的修改状态粘性监听，编辑后撤销可能返回副本。review 在开放交互前确认修订状态并保存独立基线；真实浏览器已验证修订作者、导出修订节点及无输入返回，移动设备尚未验收。view 依靠 WOPI 只读权限且仅无版本写入时返回 unchanged。下载与幂等 ack 已实现，ack 本身不证明客户端文件摘要；本轮浏览器验收另外下载并比对了摘要。长期恢复、会话清理、跨进程协调和 WOPI 扩展尚未完成。DOC 使用有界 CFB 目录链检查，DOCX 检查 ZIP 中央目录及条目限制；均不能替代引擎打开或完整文档安全检查。上传目前以内存缓冲，最多同时两个导入，生产仍需流式持久化及磁盘限额。WebView bridge 使用随包同源官方脚本。

运行 `pnpm test` 仅验证本地桩行为，不等于真实 Collabora、OA 或设备验收。

`editor-shell/uni.webview.1.5.8.js` 来自 DCloud 官方 `https://github.com/dcloudio/uni-app` 的 `uni-app-vue2-dev/dist/uni.webview.1.5.8.js`，本副本 6641 字节，SHA-256 `5ce885a6a9a3864d6fe63309a73a4d8275d3701a48160c9123f768402a3b4df8`；同目录附官方仓库 LICENSE，脚本由本站同源提供。桥在宿主的触发时机仍须设备验证。

## 2026-11-19 中断恢复修正

- shell 在输入队列屏障确认并冻结输入后，先发送 `save-prepared` 或 `baseline-prepared`，再发带 nonce 的 `Action_Save`。`Action_Save_Resp` 无关联 nonce，仅用于提示，不再把自动保存或 `unmodified` 响应当作当前保存失败。
- 网关仅由 nonce 匹配且持久化完成的 WOPI PUT 结算。保存超时 120 秒保留会话并允许重试；已完成的会话不能以新 requestId 再次 finalize，已有 requestId 的结果仍可幂等查询。
- review 在 TrackChanges=true、ShowTrackedChanges=false 确认并持久保存初始化基线前禁止输入，之后才安装粘性的 ModifiedStatus 监听。作者由 WOPI UserFriendlyName 提供。
- 保存修改后的 `node --check server.js`、`node --check ../editor-shell/shell.js` 通过；当时 `node --test gateway.test.js` 1/1 通过。覆盖非法屏障拒绝、保存超时重试、无内容输入但重序列化返回 unchanged、review 基线与修改导出、ack 幂等及终态禁止新保存。桩测试不代表真实引擎或移动端结果；后续鉴权测试结果另行记录。

## 本轮真实浏览器验收（2026-11-19）

对 `https://oo.gzjtjt.cn/collabora/app/` 使用 Orca 内置浏览器、隔离 JWT 会话和专用 DOCX 测试文件；没有使用业务原件或覆盖原文件。

| 用例 | 真实结果 |
| --- | --- |
| edit 打开不输入，点击保存并返回 | `unchanged`；没有导出文件 |
| view 打开后关闭 | 编辑器 `isEditMode=false`，服务端返回 `unchanged` |
| review 不输入，等待基线完成后保存 | TrackChanges=true、ShowTrackedChanges=false，返回 `unchanged` |
| review 键盘输入并保存 | 文首 `WEB-REVIEW 2026-11-19 09:16:39 `；导出 v2，5281 字节；DOCX `w:ins` 作者为“Web验收作者”，`w:trackRevisions` 存在；下载 SHA-256 与服务端一致，ack=204 |
| edit 键盘输入后下一条命令立即点击保存 | 文首 `WEB-EDIT 2026-11-19 09:18:11 `；导出 v1，5162 字节，`w:ins` 数量为 0；下载 SHA-256 一致，ack=204 |

review 导出 SHA-256：`a318ab86f166290475e54e0c2392d123a5c5ceedf0637afbe1578baee62924e4`。
edit 导出 SHA-256：`9cde4ebb6db7a189fdf43760f5fd5f078e991ee34a639397e467b4fd094aab3f`。
服务端证据：`/data/collabora-online/tools/resume-review-output.docx`、`resume-edit-output.docx`；本机副本在用户私有 `.collabora-build` 目录。会话 JSON 含临时凭据，不纳入仓库。

以上证明服务端与桌面浏览器的本轮保存链路，不能替代 Android/iOS WebView、中文 IME 组合输入、断网恢复及业务登录验收。“立即保存”仍包含 CLI 调用间隔，不证明零时延竞态完全消除。无修改依赖粘性 ModifiedStatus，编辑后撤销可能返回副本。
