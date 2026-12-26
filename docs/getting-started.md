# 安装与账户配置

[English](getting-started.en.md) · [在线体验](https://cfdeck.bevelic.dev/?lang=zh-CN#try) · [功能与限制](capabilities.md)

## 运行

- **Mac** 需要 Apple 芯片和 macOS 26 或更高版本。从 [Releases](https://github.com/barogram/CFDeck/releases/latest) 下载以 `-macOS-arm64.dmg` 结尾的磁盘映像和同名 `.dmg.sha256` 文件，在下载目录执行 `shasum -a 256 -c CFDeck-*-macOS-arm64.dmg.sha256`。校验通过后打开 DMG，将 CFDeck 拖到「应用程序」。如需保留旧版，可先将旧版改名。此版本采用临时签名，未经 Apple 公证。首次打开若被拦截，请先核对来源和校验值，再参照 [Apple 安全打开应用指南](https://support.apple.com/zh-cn/102445) 操作。
- **iPhone / iPad** 需要 iOS 或 iPadOS 26 及以上。到 [Releases](https://github.com/barogram/CFDeck/releases/latest) 下载 IPA 和同一版本的 SHA256SUMS，放在同一目录执行 `shasum -a 256 -c SHA256SUMS`。普通真机要求[有效代码签名](https://support.apple.com/guide/security/app-code-signing-process-sec7c917bf14/web)。未签名 IPA 不能直接点开安装。
- **本机调试** 在 Xcode 中打开 `CFDeck.xcodeproj`，选择 CFDeck 和 iPhone 模拟器、iPad 模拟器或 My Mac (Mac Catalyst)，按 ⌘R。模拟器无需加入付费开发者计划。
- **真机调试** 用 Xcode 打开工程，在 Signing & Capabilities 选择自己的开发团队和可用的 Bundle ID，按 Xcode 提示配对设备、启用开发者模式并运行。个人团队的签名有期限，过期后需重新构建。参见 [Apple 本机运行指南](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)。

## 连接 Cloudflare

在 [Cloudflare 控制台](https://dash.cloudflare.com/) 复制 Account ID，再创建限定资源范围的 [API Token](https://dash.cloudflare.com/profile/api-tokens)。输入这两项，点「连接账户」。默认只读。

点资源页上的「＋」或「本机只读」，核对账户、凭证和适用服务。开启「允许修改资源」并保存，即可在当前页继续操作。这个开关影响本机共用该凭证的所有服务，可在「设置 → 账户 → 对应凭证」关闭。指定服务的专用 Token 优先于默认 Token。若服务端返回 HTTP 403，请按[权限指南](token-permissions.md)检查云端权限和资源范围。

默认简体中文，连接页的地球按钮和「设置」都能切换英文。在「概览」点账户名称可切换账户。在「设置」点账户可以修改名称、Token 和代理，或连接其他服务。移除账户只影响本机数据。

## 不输入密码的启动方式

1. 优先读取应用进程的 `CF_ACCOUNT_ID` 和 `CF_API_TOKEN`。两项须同时非空。可选 `CF_ACCOUNT_NAME` 和 `CF_ALLOW_WRITES=1`。不会执行 shell 配置文件，也不会读取登录邮箱来代替 Token。
2. Mac Catalyst 依次尝试 `~/.config/cfdeck/config.json` 和应用支持目录下的 `CFDeck/config.json`。iOS 只读取自身容器。没有目录访问权限时，可通过「更多选项 → 导入配置」或「设置 → 导入配置」从「文件」选择 JSON。
3. 未提供外部配置时自动恢复加密工作区。外部配置有变化时按账户 ID 更新默认 Token，保留专用 Token 和独立集成。来源未变时保留应用内编辑和已移除状态。再次导入同一文件可强制重新应用。

JSON 格式如下，替换占位内容后使用。

```json
{
  "name": "Cloudflare",
  "accountID": "<32 位账户 ID>",
  "token": "<API Token>",
  "allowWrites": false
}
```

Mac 本地文件建议设置目录权限 700、文件权限 600。JSON 本身是明文，导入后请妥善处理原件。从访达启动的应用可能没有终端环境变量。需传递当前 shell 配置到模拟器时，在仓库执行 `scripts/run-apple.sh`，可附加模拟器 UDID。不要把密钥写进共享 Xcode Scheme。

## 配置同步

不需要跨设备时，保留「设置 → 配置同步 → 仅本机」。应用启动、退出和切换账户都不会触发同步。

1. 在第一台设备打开「配置同步」，启用手动同步。选择 iCloud Drive 中的专用文件夹，或填写已有的 HTTPS WebDAV 文件夹地址、用户名和应用专用密码。选择普通本地文件夹只会写入本机。
2. 点「生成同步密钥」，把密钥另存到安全位置。复制使用本机剪贴板，60 秒后过期。其他设备需要同一密钥，CFDeck 无法代为找回。
3. 点「比对本机与远端」，核对上传和导入的账户，确认后才会写入 `CFDeck-v1.enc`。单点「保存设置」不会上传。等待云盘完成传输，再到其他设备通过「设置」或连接页的「更多选项」选择同一位置，粘贴密钥、比对并确认。
4. 同一账户存在差异时，选择保留本机或使用远端的整份配置。导入或改用远端配置后，要在本机重新开启写权限。应用与账户代理、写权限、设备密钥、同步密钥和 WebDAV 登录信息都不随账户同步。

同步文件包含账户 Token 和已配置集成的凭据。移除本机账户不会删除远端副本，再次合并会导入它。停止同步时关闭开关并保存，已有文件仍会保留。如需作废凭据，请在对应服务撤销。WebDAV 使用 GET 与条件 PUT，更新已有文件需要服务器返回强 ETag。文件已变化时请重新比对，避免同时在多台设备上操作。

## 网络与隐私

「设置 → 应用代理」支持无需认证的 HTTP CONNECT 和 SOCKS5。应用代理开启时优先用于所有账户和 WebDAV，关闭后恢复各账户的代理设置。代理测试仅访问 Cloudflare 公开 IP 列表，不携带账户 Token。iCloud Drive 传输由系统处理。访问局域网代理或自建服务时，系统可能请求本地网络权限。

「检查解析」将所选名称和类型发给 Cloudflare 公共 DNS 解析器。返回记录只说明当时的公共解析结果，无法证明源站或网页可用。应用不采集行为数据，没有后台定时巡检。详见[安全说明](../SECURITY.md)。

## 常见操作

- 「域名与站点」列出接入 Cloudflare 的站点和本账户注册的域名。同名的只出现一次。点「在本账户注册」管理自动续费。注册商、到期日或 DNS 记录数显示「—」时，请检查[读取权限](token-permissions.md)，部分域名没有公开到期信息。
- 「查找域名」可以按关键词搜索。选中候选域名后点「核验当前状态」，或切到「完整域名」直接查首年和续费价格。不可注册也可能是后缀不支持或名称被保留。下单和付款在 Cloudflare 完成。
- 「邮件路由」按域名列出普通规则总数和启用数，Catch-all 单列。路由已打开时仍可能出现 DNS 配置异常，点进域名查看「收信设置与 MX / SPF」。
- Mac 和宽屏 iPad 可以直接点行尾的版本、部署、文件或日志。手机上向右滑动对应行，或长按查看操作。汇总如注明「已载入」或「本页」，请载入更多或翻页查看其他资源。
- 「DNS 搜索」默认选「全部域名」。输入 `blo` 后回车，可以按域名、类型和代理状态（全部、已代理、仅 DNS）组合筛选。在「全部域名」点加号，直接选择目标域名。在单个域名下点「更多操作」可导入或导出 BIND 文件。记录名支持 `@`、`blog` 与完整域名，嵌套子域请填写完整名称。
- 「服务 → Tunnel」可检查连接、主机名与私网路由。删除前需解除依赖，权限不够时不会跳过检查。
- 「服务 → R2 存储桶 → 选择桶 → CORS 与生命周期」可直接添加规则，列表为空时也有添加按钮。Cloudflare 会整体替换 [CORS](https://developers.cloudflare.com/api/r2/buckets/cors/methods/replace/) 或[生命周期](https://developers.cloudflare.com/api/r2/buckets/lifecycle/methods/replace/)规则。CFDeck 保存前重新核对原有策略，保存后回读。启用自动删除时务必核对前缀，留空会匹配整个桶。文件上传和删除使用单独的 R2 S3 凭证。
- 「服务 → 域名与站点 → 选择域名 → SSL/TLS → 申请源站证书」仅需粘贴在源站生成的 PEM 格式 CSR。填写当前域名及其子域名，选择证书类型和有效期，核对后提交。复制签发的 PEM 证书到源站，私钥始终留在服务器上。
- 「设置 → 显示 API 令牌管理」默认关闭。开启后从「服务 → API 令牌管理」进入。先选「账户令牌」或「用户令牌」，再点加号。可以从 Pages、Workers、DNS 常用权限开始，也可以添加多条策略。每条策略分别选择允许或拒绝、权限组和资源范围。点「下一步」核对授权后再提交。详见[管理凭证要求](token-permissions.md#cloudflare-token-management)。
- 「服务 → Workers」或「已部署脚本」可管理 UTC 定时触发器、公开与预览访问、日志和标签。分流部署会立即改变生产流量。选择两个已有版本并核对百分比后再提交。
- 「服务 → Pages 项目」可区分生产和预览环境的变量与密钥、修改构建设置或发布已连接的 Git 分支。到「构建与部署」选择一次部署，查看阶段与日志。在「资源绑定」中先选生产或预览环境，再添加、修改或删除绑定。下次部署时生效，删除绑定会保留对应的数据库、桶或其他资源。
- 给 Worker 改名时，在 Worker 详情点「编辑」，修改「Worker 名称」，点「保存」并核对变更。改名后检查引用旧名称的部署脚本和 workers.dev 地址。
- 在 Worker 的「新版本与变量」上传单个 JavaScript ES 模块，或增删改文本变量。保存后生成未部署版本。确认要切换线上流量时，再到「版本」部署，或选择「分流部署」。
- 「服务 → Access」中的服务令牌供客户端访问受保护的应用。创建和轮换后请当场保存密钥。管理 Cloudflare API 权限请用「API 令牌管理」。
- Mac 上 ⌘K 打开 DNS 搜索，⌘, 打开设置。

## 软件更新

在「设置 → 软件更新」点「立即检查」。还没连接账户时，从「更多选项 → 软件更新」进入。自动检查默认关闭。开启后，启动或返回前台时每 24 小时最多检查一次 GitHub 正式版，沿用应用代理。

- Mac 版开启后自动下载。下次启动时验证并安装，也可以先保存手头的工作，再点「安装并重新打开」。关闭自动检查会停止下次启动时的自动安装。安装位置应为可写的 `/Applications/CFDeck.app` 或 `~/Applications/CFDeck.app`。旧版保存在 `~/Library/Application Support/CFDeck Backups`，若主目录在另一卷则保存在应用所在目录下的 `.CFDeck Backups`。如需恢复，退出后用备份替换当前应用。
- iPhone 和 iPad 在发现更新后可选择「下载更新 → 保存 IPA」，自行签名后安装。
- 旧版本没有更新入口时，先从 GitHub 手动升级到 v0.0.8 或更高版本。若发布签名尚未就绪，可稍后重试或手动下载安装。
