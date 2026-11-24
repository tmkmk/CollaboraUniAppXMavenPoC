# Windows 连接 iPhone 验收记录

## 当前状态（2026-11-18 22:10）

Mac 负责构建，iPhone 通过 USB 连接 Windows。验收使用隔离宿主、测试文档和测试资源。

| 项目 | 实际结果 |
| --- | --- |
| 设备和安装 | iPhone10,3，iOS 16.7.16；classic 宿主 2.5.34（20534）及 uni-app x 宿主 2.5.35（20535）均签名、安装及启动成功。 |
| 引擎初始化和打开 | 测试 DOCX 成功打开并显示正文；Windows 可通过 Web Inspector 枚举宿主和编辑器页面。 |
| 头部输入 | 编辑器画布确认光标位于标题前；通过 WebKit `execCommand('insertText')` 输入 `2026-11-18 19:23:07 `，观察到 `beforeinput`、`input` 事件，画布亦显示内容。这些事件不代表物理键盘输入。 |
| 保存和取回 | 返回宿主后得到 SDK 导出路径及 Documents 取证副本；拉回 DOCX 并解析，首段以本次时间戳开头。输出 SHA-256：`3839e1a7c0fe0276daa4592d25fea8a094b128a5978f2842e0b3cafa523e671a`。 |
| 原件 | 本地源和保存后重新从 HTTPS 下载的源文件 SHA-256 均为 `ea05f8e73300a029e6c0692624a9e8d7749c90149228e327a1b03e7dc3296c7d`，与初始值一致。 |
| 重复打开和无修改 | 同一进程再次打开测试源、不修改直接关闭，宿主返回空字符串，按钮恢复。 |
| 二进制 DOC | 输入 `2026-11-18 19:44:15 ` 后保存为 CFB 格式，本机 LibreOffice 读取到时间戳；本地返回路径可再次打开并无修改返回空字符串。服务器源 SHA-256 保持 `d212a56b850eb07b64d330beeb98affe2e28ff027b839b5d8cf87f77ce626494`。 |
| review | classic 和 x 均实测有作者时 `w:ins` 包含时间戳且 `w:author=Acceptance`，不输入关闭返回空字符串；classic 空作者降为 edit 且输出无 `w:ins`。 |
| view | classic 和 x 点击编辑后仍 readonly；直接发送切换和 UNO 插入消息后，工作副本 SHA 与源一致，关闭返回空字符串。 |
| 上传 | 三参返回的解码绝对路径直接传入 `uni.uploadFile`，classic 和 x 均返回 HTTP 200，服务端 SHA 与设备取回文件一致。x 输出 SHA 为 `06abb9561f82072d01e94f4a41384491d2c83e872a2547fc5f956e6b31d68b01`。 |
| 低层接口 | classic 真机 `openDocument` 完整对象参数、`insertText`、`replaceText`、`saveDocument`、`closeDocument` 和 `executeUnoCommand` 已观察真实事件；非空 UNO 参数插入后输出首段为 `UNO-PAYLOAD Collabora iOS acceptance`。保存后输入并 Undo，再关闭仍返回包含首次保存内容的文件。 |
| 连接稳定性 | 页面运行约 39 秒后进入编辑时连接保持正常；更多冷启动和离线场景待验证。 |
| 最新 x 回归 | 2.5.35 真机输入 `2026-11-18 22:06:42 `，取回 DOCX 首段匹配，SHA-256 为 `fcfb0fe7c3d3632558695edec39b71c0d28b59d17a37cc88a6233728e8cfc392`；服务器源 SHA 未变。 |
| 尚待验证 | x 空作者、真实物理键盘或输入法、离线和错误注入场景。 |

输入前和输入后截图分别保存在本机受限目录 `C:\Users\macxi\.collabora-build\classic-07-edit-connected.png` 和 `classic-07-after-input.png`。取回的测试副本为该目录下 `classic-saved-192307.docx`。

## 已验证通道

- Windows 使用独立 Python 3.12 环境及 `pymobiledevice3`，通过 installation proxy 安装 IPA，DVT 启动验收进程并截图，通过 Web Inspector 操作验收页面。
- Debug 验收宿主提供 Documents 取证副本，使用应用容器通道取回；这不表示其他应用容器可访问。
- 签名 IPA 使用 `ditto --norsrc` 打包；此前包含 AppleDouble 文件的包被设备拒绝，修正打包后安装成功。
- 测试源为 `https://gjy.gzjtjt.cn/appsource/ios/acceptance/ios-acceptance-20261118-92c72c7d.docx`，不覆盖业务文档。

## 历史问题与未完成项

- 初次初始化遇到系统已有字体的 CoreText 305；精确匹配 PostScript 名称后复用，2.5.14 实机初始化通过。
- 旧版本保存时 Web 脚本引用的 `ChangeOutbox` 未暴露，关闭后未返回；2.5.15 使用窄接口和关闭屏障，实际保存已通过。
- 旧版 x 宿主缺少 KSCrash 和 uni-network；补齐后启动、编辑和上传实测通过。
- 旧版 `executeUnoCommand` 对象参数桥接失败；调整默认参数后，空对象、省略参数和非空对象均收到 `commandDispatched`，非空插入已通过输出内容核验。
- 编辑前曾出现间歇性 `proxy error`，已定位并修复移动端连接超时判断；新版页面运行约 39 秒后编辑实测连接保持正常，更多冷启动和离线场景仍待验证。
- 使用 Web Inspector 直接关闭 view 时出现一次 `SIGABRT`，栈位于 WebKit `Inspector::RemoteConnectionToTarget::close`；延迟点击并先断开 Inspector 后返回正常。不能据此排除其他崩溃原因。
- uni-app x 使用独立原生宿主；完成原生链接不等于真机验收通过。
- 应用运行日志可能包含设备或用户信息，应限时采集并保存在本机受限目录，不提交仓库。
