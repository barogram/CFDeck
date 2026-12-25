<p align="center"><img src="site/icon.png" alt="CFDeck" width="92"></p>

# CFDeck

[English](README.md) · [官网](https://cfdeck.bevelic.dev/) · [在线体验](https://cfdeck.bevelic.dev/#try) · [下载](https://github.com/barogram/CFDeck/releases/latest) · [权限指南](docs/token-permissions.md)

**SwiftUI** · iOS 26+ · iPadOS 26+ · macOS 26+ (Apple silicon) · [MIT](LICENSE)

CFDeck 把常用的 Cloudflare 服务放进一款 Apple 原生应用。可以跨站点查找解析记录，排查隧道连接，上传文件到 R2，或者把生产流量切回上一个 Worker 版本。

## 开始使用

1. 从 [GitHub Releases](https://github.com/barogram/CFDeck/releases/latest) 下载。Apple 芯片 Mac（macOS 26+）选择 DMG，打开后将 CFDeck 拖到「应用程序」。Mac 版采用临时签名，未经 Apple 公证。iPhone、iPad 选择未签名 IPA，安装前需自行签名。
2. 填写账户 ID 和 API Token，或[导入配置文件](docs/getting-started.md)。默认简体中文，在连接页右上角或设置中可切换英文。
3. 新 Token 默认在本机只读。点「＋」或「本机只读」可查看当前凭证和适用服务，按需开启「允许修改资源」。Cloudflare 仍按 Token 的实际权限处理请求。

| 功能 | 常用操作 |
| --- | --- |
| 概览 | 查看域名流量趋势、到期提醒、隧道状态、Workers 错误和 Pages 部署失败 |
| 站点 | 跨域名搜索 DNS，按代理状态筛选、检查公共解析、编辑记录，导入导出 BIND，用 CSR 申请源站证书，管理自动续费和重定向 |
| 网络 | 管理 Tunnel、主机名、私网路由、虚拟网络、自托管 Access 应用和策略 |
| 存储 | 管理 R2 桶、自定义域名、生命周期与 CORS。通过单独的 S3 凭证上传、下载、复制和删除对象 |
| 邮件 | 管理转发规则、Catch-all、目的地址与收信 DNS。可单独接入 Resend |
| API 令牌 | 在「设置」开启「显示 API 令牌管理」。按站点、账户和用户授权，核对有效期与 IP 限制，启停、轮换或删除云端令牌 |
| Workers | 管理路由、密钥、域名、定时触发器、日志和标签，查看绑定与版本，切换或分配生产流量 |
| Pages | 管理项目、域名、生产与预览变量、密钥、构建设置，触发 Git 部署、查看日志、重试或回滚 |
| AI | 查看网关日志和用量，管理路由与模型别名，运行向量化和语音转写 |
| 可选集成 | 使用各自的凭证连接 Tailscale、Headscale 和 Pangolin |

## 配置与安全

**应用无遥测、广告、崩溃上报或后台轮询。** CFDeck 直接访问已配置服务的 API。启动时优先读取环境变量和本地 JSON，账户信息加密保存在设备上，日常启动无需输入口令，也不调用钥匙串。解密密钥和密文位于同一私有目录，能读取两份文件的人可以还原配置。详见[安全说明](SECURITY.md)。

「设置 → 软件更新」可手动检查 GitHub 正式版。自动检查默认关闭。开启后，Mac 会下载并验证新版，下次启动时备份并替换旧版。iPhone 和 iPad 可下载 IPA，自行签名后安装。

[配置同步](docs/getting-started.md#配置同步)默认关闭。选择 iCloud Drive 文件夹或 HTTPS WebDAV，可手动比对并合并加密账户。同步密钥单独保管，导入的账户默认只读。HTTP 或 SOCKS5 代理可以按应用或账户设置。

Apple 原生版从 **v0.0.1** 开始。旧版仍可通过原发布标签下载。新版不会自动读取旧版凭证，首次使用请重新配置。

[安装与配置](docs/getting-started.md) · [开发指南](docs/development.md) · [验收范围](docs/acceptance.md) · [更新记录](CHANGELOG.md) · [MIT 许可](LICENSE)

如果用着顺手，欢迎在 GitHub 点个 Star。遇到问题可以[提交 Issue](https://github.com/barogram/CFDeck/issues)，请先隐去密钥、域名和账户信息。
