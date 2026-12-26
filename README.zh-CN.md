<p align="center">
  <img src="site/icon.png" alt="" width="88">
</p>
<h1 align="center">CFDeck</h1>
<p align="center">用 Mac、iPhone 和 iPad 管理 Cloudflare</p>
<p align="center">
  <a href="https://cfdeck.bevelic.dev/?lang=zh-CN">官网</a> ·
  <a href="https://cfdeck.bevelic.dev/?lang=zh-CN#try">在线体验</a> ·
  <a href="https://github.com/barogram/CFDeck/releases/latest">下载最新版</a> ·
  <a href="docs/getting-started.md">使用指南</a> ·
  <a href="README.md">English</a>
</p>

CFDeck 是一个用 SwiftUI 开发的开源 Cloudflare 客户端。打开概览就能看到各域名过去 24 小时的流量、快到期的域名、异常隧道和失败的部署。点进对应服务，可以改解析、给 Worker 分配流量，或查看 Pages 构建失败在哪一步。

<p align="center">
  <a href="site/mac.webp"><img src="site/mac.webp" alt="Mac 侧栏与概览，显示流量、隧道和域名到期提醒" width="71%"></a>
  <a href="site/phone.webp"><img src="site/phone.webp" alt="iPhone 概览与底部导航" width="24.5%"></a>
</p>

## 在浏览器里试试

打开[官网交互区](https://cfdeck.bevelic.dev/?lang=zh-CN#try)，无需登录或提供 Token。

- 在「概览」切换域名，比较请求量和传输量。
- 在 DNS 搜索 `blo`，打开 `blog.example.org`，修改记录内容或切换代理。
- 在 Workers 拖动滑块，给新版本分配 5% 的流量，点「应用分流」。

网页只操作当前页面的样例数据，点「重置」即可恢复。管理自己的账户需要安装应用。

## 安装

| 设备 | 下载与安装 |
| --- | --- |
| Apple 芯片 Mac，macOS 26 或更高版本 | [下载 DMG](https://cfdeck.bevelic.dev/?lang=zh-CN#download)，打开后将 CFDeck 拖到「应用程序」。Mac 版采用临时签名，未经 Apple 公证。 |
| iPhone、iPad，iOS 或 iPadOS 26 或更高版本 | [下载 IPA](https://cfdeck.bevelic.dev/?lang=zh-CN#download)，用自己的证书签名后安装。也可以直接用 Xcode 运行源码。 |

[GitHub Releases](https://github.com/barogram/CFDeck/releases/latest) 提供安装包、SHA-256 校验文件和更新说明。「设置 → 软件更新」可开启自动检查。Mac 下载并验证新版后，下次启动时会先备份旧版再安装。iPhone 和 iPad 仍需自行签名。

## 连接账户

1. 打开 [Cloudflare 控制台](https://dash.cloudflare.com/)，复制 Account ID。按[权限指南](docs/token-permissions.md)创建 [API Token](https://dash.cloudflare.com/profile/api-tokens)，只勾选需要的服务和域名。
2. 在 CFDeck 填入这两项，点「连接账户」。先用默认的只读模式查看资源。在概览顶部点账户名可切换账户。
3. 要修改资源时，点「本机只读」或「＋」，核对当前凭证和共用它的服务，开启「允许修改资源」并保存。若仍提示 403，请核对 Token 的权限和资源范围。

同一账户可以共用一个 Token，也可以给某些服务指定专用 Token。比如，默认 Token 只读，另给 Workers 配一个能发布的 Token。专用 Token 优先，授权失败时不会自动换用其他凭证。

Mac 上按 <kbd>⌘</kbd> <kbd>K</kbd> 搜索所有域名的 DNS 记录，按 <kbd>⌘</kbd> <kbd>,</kbd> 打开设置。应用默认使用简体中文，连接页和设置里都能切换英文。

## 支持的功能

| 服务 | 可以做什么 |
| --- | --- |
| 域名与站点 | 在同一行查看站点状态、DNS 记录数、注册商和到期日。可添加、暂停或移除站点，管理本账户的自动续费。用「查找域名」核验可注册性和报价，购买在 Cloudflare 完成。 |
| DNS | 跨域名搜索，按类型和代理状态筛选，编辑 21 种记录，批量切换代理，导入导出 BIND 文件，检查公共 DNS 应答。 |
| SSL 与重定向 | 修改 SSL/TLS 设置，用 CSR 申请源站证书或吊销证书，管理批量重定向列表和规则。 |
| Workers | 创建、改名和删除 Worker，管理域名、路由、密钥、定时触发器、日志和标签。上传单个 JavaScript 模块，修改文本变量，查看版本并分配流量。 |
| Pages | 管理项目和域名，分别配置生产与预览环境的变量、密钥和资源绑定。从 Git 分支部署、查日志、重试或回滚。 |
| Tunnel 与 Access | 管理隧道、公开主机名、私网网段、私有主机名和虚拟网络。配置自托管应用、访问策略和服务令牌。 |
| R2 | 管理存储桶、自定义域名、公开访问、CORS 和生命周期规则。另配 S3 凭证后可上传、下载、复制、删除文件，生成直链或 Markdown。 |
| Email Routing | 按域名查看路由状态、启用规则数和 Catch-all。生成随机别名，编辑转发规则、Catch-all、目的地址和收信 DNS。 |
| AI Gateway 与 Workers AI | 管理网关、自定义域名、路由和模型别名。查看请求日志、提交评分、查用量、生成向量或转写音频。 |
| API 令牌 | 在「设置」开启「显示 API 令牌管理」，按域名、账户或用户分配权限，设置有效期和 IP 限制，启停、轮换或撤销令牌。 |

[按操作查找入口和限制](docs/capabilities.md) · [配置 R2 和独立服务](docs/token-permissions.md#optional-connections)

Tailscale、Headscale、Pangolin 和 Resend 可单独接入，分别使用各自的凭证。CFDeck 不接管系统 VPN。

## 数据与隐私

CFDeck 直接访问你配置的服务。应用没有遥测、广告、崩溃上报或后台轮询。首次连接后，账户保存在设备上，重新打开无需输入口令。

- 启动时优先读取环境变量和[本地配置文件](docs/getting-started.md#不输入密码的启动方式)。应用不调用钥匙串。工作区密文和解密密钥存放在同一私有目录，能读取两者的人可以还原账户。导入的 JSON 原件仍是明文。
- [配置同步](docs/getting-started.md#配置同步)默认关闭。可以手动比对并合并 iCloud Drive 或 HTTPS WebDAV 中的加密配置。同步密钥需单独保管。
- 可为整个应用或单个账户设置 HTTP CONNECT 或 SOCKS5 代理。应用代理优先。网络请求和凭证保护范围见[安全说明](SECURITY.md)。

## 从源码运行

用 Xcode 26 或更高版本打开 `CFDeck.xcodeproj`，选择 `CFDeck` 和 iPhone 模拟器、iPad 模拟器或 My Mac (Mac Catalyst)，按 <kbd>⌘</kbd> <kbd>R</kbd>。构建和测试命令见[开发指南](docs/development.md)。

如果有一项常用操作还得回网页版完成，欢迎[提个 Issue](https://github.com/barogram/CFDeck/issues/new/choose)，写清从哪个页面进入、想完成什么。请隐去 Token、账户 ID、域名和请求内容。安全问题请按[安全说明](SECURITY.md)私下报告。

[参与贡献](CONTRIBUTING.md) · [更新记录](CHANGELOG.md) · [MIT 许可](LICENSE)

CFDeck 是独立开源项目，与 Cloudflare 没有隶属关系。
