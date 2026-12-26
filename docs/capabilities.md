# CFDeck 功能清单

[English](#english) · [连接账户](getting-started.md) · [Token 权限](token-permissions.md) · [官网体验](https://cfdeck.bevelic.dev/?lang=zh-CN#try)

在 iPhone 上从「服务」进入，Mac 上可从侧栏直接打开。新凭证默认只读。保存时遇到权限错误，请核对当前服务实际使用的 Token。若提示「已提交」但无法核对结果，先刷新资源，避免重复创建。

| 入口 | 可用操作 | 注意事项 |
| --- | --- | --- |
| 概览 | 切换账户，按全部域名或单个域名查看请求、传输和访问趋势。查看到期提醒、隧道、Worker 错误、部署异常和 AI 用量 | 数据取决于可访问的资源、分析权限和时间范围。没有统计不代表服务离线 |
| 域名与站点 | 查看站点状态、DNS 数量、注册商和到期日。添加、暂停、恢复或移除站点 | 站点可以在第三方注册。移除站点会影响 Cloudflare 服务，域名注册仍保留 |
| DNS 搜索 | 按名称或内容跨域名搜索，筛选类型和代理状态。增删改查记录、批量代理和删除、导入导出 BIND、检查公共解析 | 部分类型使用结构化 JSON。检查解析不能证明网页或源站可达。批量操作可能部分成功 |
| 域名与站点 → SSL/TLS | 修改加密模式、Universal SSL，查看边缘证书。用 CSR 申请源站证书，读取 PEM 或吊销 | 私钥留在源站。更换证书时先安装新证书并确认服务可用，再吊销旧证书 |
| 域名与站点 → 查找域名 | 搜索候选，核验可注册性、首年和续费价格。已有注册在「在本账户注册」里管理自动续费 | 购买或转移在 Cloudflare 完成。续费可能产生费用 |
| 批量重定向 | 创建、查看、改描述或删除列表，编辑条目、配置规则绑定和启停 | 提交整组条目后，Cloudflare 异步处理。不要同时在多个客户端修改同一列表 |
| Tunnel | 创建、检查连接、改名、管理部署令牌和入口、绑定 DNS、检查依赖后删除。管理 CIDR 路由、私有主机名路由和虚拟网络 | 无法核对依赖时禁止删除。普通表单清空路由的虚拟网络会切回默认网络 |
| Access | 管理自托管应用、策略和顺序。创建、编辑、启停、延长、轮换或删除服务令牌 | 服务令牌用于访问受保护的应用。创建或轮换时请保存一次性密钥 |
| Workers → 编辑 | 创建、改名、修改日志推送、可观测性或标签，删除 Worker | 改名后核对 workers.dev 地址和部署脚本。只改名称时不重发日志或标签设置 |
| Workers → 新版本与变量 | 上传单个 JavaScript ES 模块，增删改文本变量，生成新版本 | 不自动部署。不用单文件覆盖多模块、带源映射或静态资源的代码包。加密变量在独立入口管理 |
| Workers → 版本、运行与发布 | 查看部署历史，部署一个版本或在两个版本间分流，删除未在使用的版本。管理 Cron、公开与预览地址、路由、域名和密钥 | 部署会改变流量。不能直接改写历史版本。密钥只可替换，无法读取旧值 |
| Pages 项目 | 创建、改名或删除项目，配置域名、构建、兼容性、变量、密钥和资源绑定。发起 Git 部署，查看阶段和日志、重试、回滚或删除部署 | Git 部署需要已连接仓库。生产与预览分别设置。删除绑定保留对应资源 |
| R2 存储桶 | 创建、查看、修改默认存储类型、删除桶。管理自定义域名、r2.dev 公开访问、CORS 和生命周期 | 打开公开访问会公开对象。空生命周期前缀可匹配整个桶。无法保留的复杂规则不会用简化表单覆盖 |
| R2 → 文件 | 浏览对象、上传、粘贴图片、下载、复制、删除、复制直链或 Markdown | 需要单独的 S3 凭证。复制保留源对象。检查目标和执行复制之间仍可能有其他客户端写入 |
| 邮件路由 | 按域名查看状态、规则总数、启用数和 Catch-all。管理收信 DNS、目的地址、别名和转发规则，设置 Catch-all、丢弃或交给 Worker | 目的地址需验证。多目标或未知组合不能用单目标表单覆盖。移除目的地址会影响共用该地址的域名 |
| AI 网关 | 管理网关、域名、模型别名和动态路由。创建和部署路由版本，查看日志并提交反馈与评分 | 自定义域名可能需要配置 CNAME。日志内容由服务产生，不提供批量清空。评分提交后接口可能不返回分值 |
| Workers AI | 查看用量、模型，执行向量化和语音转写 | 推理会把选定内容发送给 Cloudflare，并可能产生费用 |
| 设置 → 显示 API 令牌管理 | 管理账户和用户令牌，设置权限组、域名范围、有效期及 IP 限制，启停、轮换或撤销 | 当前管理令牌受保护。请用另一凭证管理。云端撤销影响所有使用该令牌的客户端 |
| 设置 → 账户 | 添加、改名、切换或移除本地账户。添加、替换、改名、分配或移除默认和专用 Token | 移除本地凭证不会撤销云端令牌 |
| 设置 → 配置同步、应用代理、软件更新 | 手动比对 iCloud Drive 或 HTTPS WebDAV 配置。设置 HTTP CONNECT 或 SOCKS5 代理。检查更新 | 同步与自动检查默认关闭。iPhone、iPad 的 IPA 需要自行签名 |

## 独立服务

这些服务使用各自的 API 和凭证。不同的自建版本可能提供不同接口。

- **Tailscale / Headscale** 可查设备、IP 和路由，改名、批准路由、移除设备。Tailscale 还支持授权和标签。设备注册和 VPN 连接由原生客户端完成。
- **Pangolin** 可管理公共资源和后端目标，查看、改名、启停或删除私有资源，查看、改名或删除站点，查询域名。新建站点和私有资源仍需在 Pangolin 完成。
- **Resend** 可发送或定时发送邮件，查额度、日志和邮件详情。仅排期中的邮件可改期或取消。只有发信权限时，可能无法读取发送结果。

## English

On iPhone, open Services. On Mac, use the sidebar. [Connect an account](getting-started.en.md) and check [token permissions](token-permissions.md) before making changes. If a request was submitted but verification failed, refresh before retrying.

| Area | Operations and limits |
| --- | --- |
| Overview | Switch accounts, compare traffic across domains and inspect renewal dates, tunnel health, Worker errors, deployment failures and AI usage. Missing metrics can reflect the time range or permissions. |
| Domains & sites | Review status, record counts, registrar and expiry. Check candidate names, availability and prices. Add, pause, resume or remove sites. Manage auto-renewal under Registered here. |
| DNS | Search and edit 21 DNS record types, batch proxy changes or deletions, import/export BIND and query public DNS. A DNS answer does not test the origin server. |
| SSL and Registrar | Configure TLS and Universal SSL, inspect edge certificates, request an Origin CA certificate using a CSR or revoke one. Review registration and auto-renewal. Domain purchase and transfer are outside the app. |
| Redirects | Manage lists, entries and rule activation. Cloudflare processes list replacements asynchronously. Avoid concurrent edits. |
| Tunnel and Access | Manage tunnels, ingress, public DNS, virtual networks, CIDR and hostname routes. Configure self-hosted apps and policies. Create, edit, extend, rotate and revoke service tokens. Save one-time secrets immediately. |
| Workers | Edit names, observability, logging, tags, domains, routes, Cron triggers and secrets. Upload a single ES module or change text variables to create an undeployed version. Bundles with multiple modules, source maps or assets need an external build tool. Deploy, split traffic or remove an unused version. |
| Pages | Manage projects, domains, build settings, compatibility, variables, secrets and 12 kinds of bindings. Deployment from Git requires a connected repository. Inspect logs, retry builds or roll back. Removing a binding keeps its resource. |
| R2 | Manage buckets, default storage class, public access, domains, CORS and lifecycle. Use S3 credentials for uploads, downloads, copies and deletions. A copy keeps the source. Concurrent writes can race the destination check. |
| Email Routing | Check routing status, rule counts and catch-all state by domain. Manage mail DNS, destinations, aliases, rules and catch-all actions. Verify destinations first. The single-target editor protects unsupported rule combinations. |
| AI | Manage gateways, domains, routes, versions and model aliases. Inspect logs and submit feedback or scores. The API may omit scores on readback. Check Workers AI usage, generate embeddings or transcribe a file. Inference can incur charges. |
| Credentials | Manage local accounts and token assignments. Enable cloud token management separately to scope, rotate, disable or revoke account and user tokens. Revocation affects all clients. |
| Optional services | Inspect and rename Tailscale and Headscale devices, approve routes or remove devices. Tailscale also supports authorization and tags. Manage Pangolin public resources and backend targets. Create sites and private resources in Pangolin. Send mail through Resend and reschedule or cancel pending mail. |
| Preferences | Configure HTTP CONNECT or SOCKS5 proxies, compare encrypted accounts through iCloud Drive or WebDAV and check for updates. Sync and automatic update checks are off by default. |

## API references

[Worker edits](https://developers.cloudflare.com/api/workers/methods/edit/) · [Version patches](https://developers.cloudflare.com/api/workers/versions/latest/methods/edit/) · [Pages projects](https://developers.cloudflare.com/api/pages/methods/edit/) · [DNS records](https://developers.cloudflare.com/api/dns/records/methods/create/) · [Hostname routes](https://developers.cloudflare.com/api/network/routes/hostname/methods/edit/) · [R2 compatibility](https://developers.cloudflare.com/r2/api/s3/api/) · [Cloudflare OpenAPI](https://github.com/cloudflare/api-schemas)
