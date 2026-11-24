# pub → oo 同域名子路径部署方案（待确认）

日期：2026-11-19。本文基于本轮 SSH 只读检查，细化 [Web 完整方案](COLLABORA_WEB_ONLINE_PLAN_2026-11-19.md)。尚未安装组件、修改远端配置、reload Nginx、开放端口或部署服务；须用户确认后执行。

## 1. 现场检查结果

| 项目 | 实际结果 |
| --- | --- |
| 公网入口 | `oo.gzjtjt.cn` 解析为 `36.137.10.241`，pub承载该站点 |
| pub | `192.168.0.221`，BCLinux x86_64，SSH可用root |
| 实际Nginx | `/www/server/nginx/sbin/nginx`，主配置 `/www/server/nginx/conf/nginx.conf` |
| 站点配置 | `/www/server/panel/vhost/nginx/html_oo.gzjtjt.cn.conf`，监听80、443，已有TLS证书 |
| 扩展点 | `include /www/server/panel/vhost/nginx/extension/oo.gzjtjt.cn/*.conf` 已存在 |
| 现有根路径 | `location ^~ /` → `http://192.168.0.57:3000` |
| 现有OnlyOffice | `location ^~ /oo/` → `http://192.168.0.57:8082/`，带 `/oo` 转发前缀 |
| oo | `192.168.0.57`，BCLinux x86_64，32逻辑CPU、约64GB内存；检查时可用约60GB |
| oo数据盘 | `/data`约2TB，剩余约1.9TB；根盘剩余约36GB |
| 容器 | Docker 28.5.2；已有onlyoffice容器，宿主8082→容器80 |
| 编排工具 | `docker compose`不可用；`docker-compose`未找到 |
| 已有业务服务 | `/data/oweb`，3000监听；Node 20.20.2、Python 3.9.9可用 |
| 候选新端口 | 本轮监听列表未占用9980、18080；实施前再核对 |
| 网络 | pub→oo:8082健康检查200；oo经公网域名和经pub内网IP访问HTTPS `/oo/healthcheck`均200、TLS校验0 |
| 主机防火墙 | oo的firewalld inactive，INPUT默认ACCEPT；DOCKER-USER链存在，未见限制规则 |

复核原有服务：onlyoffice容器已运行约3个月；supervisor中的docservice、converter、example、metrics均RUNNING。oweb的Node进程正在运行，工作目录为`/data/oweb`。本轮未重复启动或重启这些正常运行的服务。

3000根页面超时已定位：`/data/oweb/app.js`第81行的`app.get('/')`回调为空，没有发送响应；不是Node服务未启动。该代码本轮未修改。

只读验证结果：oo本机3000的`/images/favicon.ico`返回200；8082的编辑器`/web-apps/apps/api/documents/api.js`返回200；公网`/images/favicon.ico`和`/oo/web-apps/apps/api/documents/api.js`均200，`/oo/healthcheck`返回true。说明原有业务静态入口和OnlyOffice基础服务可用；尚未用真实业务授权文件验证本轮完整编辑保存流程，不把基础检查写成全功能验收。

Nginx现有配置检查通过，但存在原有duplicate MIME、proxy headers hash和其他server_name冲突警告。这些不是本次产生，本次不修改其他站点以消除警告。

共用`/www/wwwroot/plugins/__plugins__/proxy.conf`会隐藏CSP、X-Frame-Options等头，并注入通用CORS。新Collabora路径不复用此文件，使用独立明确配置，保留编辑器返回的安全头。

## 2. 推荐拓扑

命名统一采用正确拼写：产品名为 `Collabora`，URL 与目录使用小写 `collabora`。取代上一稿平级`/collabora-app/`等设计。所有新增公网路由都位于唯一父前缀`/collabora/`下，后续应用、网关和引擎配置使用同一拼写。

```text
手机/浏览器
  https://oo.gzjtjt.cn:443
            |
            v
pub现有Nginx，192.168.0.221
  /                         → 原oweb:3000（保持）
  /oo/                      → 原OnlyOffice:8082（保持）
  /collabora/               → oo:9980 Collabora Online（新增）
  /collabora/app/           → oo:18080 接入网页（新增）
  /collabora/api/           → oo:18080 业务会话/上传/结果（新增）
  /collabora/wopi/          → oo:18080 WOPI接口（新增）
```

公网仍只有原域名及其现有HTTP/HTTPS入口，不新增公网监听端口、不新增域名。9980和18080仅供内网通信，绑定oo的内网地址；结合精确访问控制限制来源。不能因为地址叫“内网”就默认已被防火墙隔离。

四个location在同一个server级并列声明，形成URL父子层级，不必嵌套Nginx配置。最长前缀优先：`/collabora/app/`、`/collabora/api/`、`/collabora/wopi/`先匹配网关，其他`/collabora/`请求匹配引擎。三个网关子前缀为保留名称，锁定引擎版本时检查没有同名原生路由。

入口示例：

- WebView：`https://oo.gzjtjt.cn/collabora/app/`。
- 业务API：`https://oo.gzjtjt.cn/collabora/api/v1/sessions`。
- WOPI：`https://oo.gzjtjt.cn/collabora/wopi/files/{fileId}`。
- 引擎discovery：`https://oo.gzjtjt.cn/collabora/hosting/discovery`。

网关原生挂载完整前缀，proxy_pass不剥离路径；Cookie Path限定到需要的子路径，静态资源和跳转地址也包含完整前缀。无尾斜杠的`/collabora/app`、`/collabora/api`、`/collabora/wopi`增加精确308规范化规则，避免误落入引擎。API调用始终使用规范地址，不能依赖客户端重定向保留POST语义。

部署前查询9980、18080路径是否已被现有业务实际使用；如冲突，先调整方案，不覆盖旧路由。

## 3. Collabora子路径必须原生支持

设置固定版本的 `net.service_root=/collabora`，将网页、discovery和WebSocket都放到该前缀；`server_name`使用外部域名，TLS在pub终止，内网HTTP按选定发行版配置TLS termination。

官方配置源码明确service_root覆盖页面、WebSocket及discovery：[coolwsd.xml.in](https://github.com/CollaboraOnline/online.mirror/blob/main/coolwsd.xml.in)。实施必须核对锁定镜像内同名配置，不直接假定main分支等于所部署版本。

关键约束：

- pub保留 `/collabora` 路径转发；不将它剥掉后再用字符串替换修补HTML。
- discovery应由 `https://oo.gzjtjt.cn/collabora/hosting/discovery` 提供；解析出的动作URL全部使用该公网HTTPS前缀。
- 客户端WSS、下载/上传辅助路径及静态资源也必须保留前缀，不能占用现有根 `/browser`、`/cool` 等路径。
- WOPISrc使用完整编码的 `https://oo.gzjtjt.cn/collabora/wopi/files/{id}`。保留原始请求URI编码，避免双重解码破坏文档URL。
- 首版Collabora通过现有域名回调WOPI；oo主机已验证此域名TLS可达，**新容器网络内仍需再次验证**，不能用宿主结果代替容器结果。
- 若公网回环后续不稳定，再为容器配置该域名→pub内网IP解析，保留域名和TLS校验；不关闭证书校验。

## 4. pub拟新增配置

新增独立文件：

`/www/server/panel/vhost/nginx/extension/oo.gzjtjt.cn/collabora-online.conf`

通过已存在的include加载，尽量不改站点主文件。下列仅为评审草案，完整配置实施时生成并执行nginx -t：

```nginx
location = /collabora {
    return 308 /collabora/;
}

location ^~ /collabora/ {
    # 无结尾斜杠，保留完整service_root及编码URI
    proxy_pass http://192.168.0.57:9980;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $connection_upgrade;
    proxy_connect_timeout 10s;
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;
    proxy_buffering off;
}

location ^~ /collabora/app/ {
    proxy_pass http://192.168.0.57:18080;
    # 配套Host、Forwarded头；保留CSP，不复用旧proxy.conf
}
location ^~ /collabora/api/ {
    proxy_pass http://192.168.0.57:18080;
    client_max_body_size 50m;
    # 与后端上传大小、超时及请求缓冲策略配套
}
location ^~ /collabora/wopi/ {
    proxy_pass http://192.168.0.57:18080;
    client_max_body_size 50m;
    # WOPI鉴权、流式写入和脱敏访问日志按协议配置
}
```

已有proxy.conf使用`$connection_upgrade`且nginx -t通过，完整实施仍核对其map实际定义与空Upgrade行为。50MB为拟定首轮限制，不是现有业务承诺；网关实际文档上限需低于multipart总请求上限。

因为server同时监听80/443，新会话、票据、上传和WOPI必须只使用HTTPS；新增路径对HTTP做安全拒绝/重定向，POST客户端必须直接调用HTTPS，不靠301隐式转换请求。不改变旧路径的HTTP策略。

`^~`新前缀可避免旧静态正则误接管；同时网关必须自行阻止目录穿越及敏感文件访问，不能依赖被跳过的旧正则。

日志对这些新增路径使用不包含query的格式或专门关闭敏感请求访问日志，避免WOPI access_token落入旧 `$request` 日志；若需新增log_format则只新增http级独立include，并明确记录额外改动。凭据不进入Git。

## 5. oo拟部署内容

独立目录 `/data/collabora-online/`：

```text
deploy/       compose与镜像digest
gateway/      新文档网关源码/制品
shell/        WebView加载的接入网页
config/       非敏感配置
secrets/      root/服务账号受限凭据
workspace/    每会话独立副本
exports/      已确认不可变导出版本
database/     独立元数据存储
logs/         脱敏日志
backups/      发布和配置备份
```

组件建议：

1. 安装固定版本Docker Compose插件；不升级Docker daemon、不重建现有OnlyOffice容器。
2. 新建独立compose项目及网络，不复用onlyoffice内部PostgreSQL/Redis卷。
3. Collabora容器绑定`192.168.0.57:9980`，首轮设置约8GB内存/4CPU限额，压测后调整。
4. 文档网关绑定`192.168.0.57:18080`，集成shell/API/WOPI；建议使用独立容器，按受支持Node LTS固定版本构建，不依赖主机Node升级。
5. 元数据建议独立PostgreSQL容器，仅compose内部网络访问、不发布宿主端口；处理文件版本事务和锁。存储文件保持不可变版本。
6. 精确新增仅针对这两个新端口的网络规则，允许pub内网来源，以及实际需要的容器来源；不得修改默认策略或影响3000/8082。Docker端口转发的访问控制检查DOCKER-USER链与原始目的端口，不能只写INPUT规则然后宣称已隔离。

仅创建目录/部署引擎不能完成在线编辑：网关需实现完整方案中的导入、授权会话、WOPI、保存版本和结果下载。新建服务可复用项目成熟工具，但不把未经核对的旧oweb登录或会话直接当成授权来源。

开发验证采用固定digest的CODE；生产切换前确认稳定支持发行和许可。首次实施不购买许可证，不承诺CODE为生产正式版本。

## 6. 同域名的特殊边界

同源子路径符合本次要求，但它们不构成浏览器安全隔离：不能以路径不同假设Cookie或同源脚本天然互不可读。

- 新应用Cookie使用独立名称、HttpOnly/Secure/SameSite和尽量小的Path；不使用可能覆盖旧站点的通用session名。
- 不注册scope为`/`的Service Worker，不修改旧站点缓存。
- iframe/session使用限定权限票据；不把业务长期token放入网页或WOPI URL。
- CSP与frame-ancestors按同域接入明确配置，不复用删除CSP的公共代理文件。
- 生产用户鉴权必须与现有业务登录机制对接；在未核对前只提供受限测试会话，不公开匿名无限文档编辑服务。
- 管理控制台路径默认拒绝公网访问，实施按镜像实际路径明确拦截；仅限维护通道。

## 7. 实施顺序与验收

1. 备份pub相关配置和校验摘要，记录既有OnlyOffice健康状态、容器ID、监听端口。
2. 在oo部署独立网关/存储/引擎，先内网验证；核对固定版本service_root和WOPI行为。
3. 新增pub扩展配置，`/www/server/nginx/sbin/nginx -t`通过才graceful reload；不restart现有服务。
4. 验证discovery动作URL、静态资源、WSS、iframe/CSP、容器回调WOPI、上传和版本下载。
5. 从独立测试文档完成编辑→保存落盘→下载→哈希/正文核对；原件保持不变。
6. 手机WebView分别验证edit/view/review、作者、无修改退出、输入法、系统返回和断线；结果仍按完整方案的三参数合同返回本地路径。
7. 比对旧`/oo/healthcheck`、OnlyOffice业务和旧路径，确保未受新路由影响；3000原有超时单独记录。
8. 最后才调整业务线上路由/移除原生依赖；此阶段不立即改mdy-app基座。

保存必须同时满足编辑器输入顺序确认与WOPI持久版本确认，不能只凭页面关闭或一次保存消息。详见完整方案第8节。

## 8. 回滚

移除本次新增pub扩展文件（保留备份），nginx -t通过后reload；停止新compose项目但保留database/workspace/exports。不使用`down -v`，不删除旧OnlyOffice容器、数据卷或oweb。

删除的防火墙规则必须精确匹配本次新增规则，保留变更清单。任何现有路径出现新增故障优先回滚新路由，再定位。

## 9. 待用户确认的具体范围

本次仅修订本地文档、读取远端状态及源码、进行HTTP GET检查；没有更改远端服务状态。已满足“检查并确保原有服务处于启动状态”的基础检查，不需要为正常服务重复执行启动。

建议批准以下一组操作：

- 使用`oo.gzjtjt.cn`的`/collabora/`、`/collabora/app/`、`/collabora/api/`、`/collabora/wopi/`四个前缀。
- 在oo创建独立项目，使用内网9980/18080，安装Compose插件并限定新服务网络访问。
- 在pub通过现有extension目录增加独立反代配置，验证后reload。
- 首先搭建CODE隔离PoC及网关，不改现有OnlyOffice/oweb，不切换业务、不云打包、不自动提交Git。

用户确认后才实施；本轮只读检查和本地方案文档已完成。现阶段无新服务可访问，不能宣布部署完成。
