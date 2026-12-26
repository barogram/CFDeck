# Changelog

## v0.1.4

- 修复 Mac 版从「API 令牌管理」打开账户设置后，鼠标点击「取消」或「保存」无响应的问题。滚动表单后也可以直接取消或保存。
- Fixed unresponsive Cancel and Save buttons on Mac when opening account settings from API token management, including after scrolling the form.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.1.3

- 修复账户设置中「取消」无法关闭弹窗的问题。保存失败时直接显示原因。
- 域名筛选和查找入口排在同一行，窄屏下查找按钮与筛选栏等高。邮件路由优先显示已启用的域名。Tunnel 和 Access 各入口显示资源数，读取失败时显示「—」。
- 在列表里查看 Worker 调用与错误、Pages 自定义域名、R2 存储类型和令牌授权策略数。支持删除的资源可从行尾发起删除，仍需确认。

- Fixed cancellation in account settings and made save errors visible immediately.
- Domain filters now sit next to lookup. Enabled email routes appear first. Tunnel and Access show resource counts, with a dash when a count is unavailable.
- Review Worker traffic, Pages domains, R2 storage classes and token policy counts in the list. Supported rows include a delete button with confirmation.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.1.1

- 「域名与站点」合并站点和注册清单，显示 DNS 记录数、注册商、到期日和转入状态。「查找域名」支持关键词建议、实时核验和报价，购买在 Cloudflare 完成。
- 邮件路由按域名汇总启用状态、转发规则数和 Catch-all。DNS 的域名、类型和代理筛选点开即可选。
- 在列表中查看部署进度、隧道健康、令牌状态和 R2 文件大小。宽屏上点行尾按钮，手机上向右滑动或长按，直接打开 Worker 版本、Pages 部署、R2 文件或 AI 网关日志。

- Domains & sites brings zones and registrations together with record counts, expiry dates and transfer status. Search for names, check availability and compare registration and renewal prices. Purchases stay on Cloudflare.
- Compare Email Routing status, rule counts and catch-all settings across domains. DNS filters now open directly to their options.
- Review deployments, tunnel health, token status and file sizes in the list. Use row buttons on wide screens or swipe right or long-press on iPhone to open Worker versions, Pages deployments, R2 files or AI Gateway logs.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.1.0

- 修复 Worker 改名后找不到保存入口的问题。编辑页直接点「保存」，弹窗核对本次变更。只改名称时保留日志、可观测性和标签。
- Workers 支持上传单个 JavaScript 模块、管理文本变量和删除未使用的历史版本。创建新版本不会自动切换流量。Pages 支持分别配置生产和预览环境的 12 类资源绑定。
- DNS 支持 21 种记录类型。修复 LOC 小数精度、私网路由编辑冲突和 Access 应用改名后显示旧名称的问题。
- 新增私有主机名路由、Access 服务令牌、源站证书吊销、R2 开发域名公开开关、AI 网关自定义域名与日志评分。改进批量重定向表单、R2 复制核验及独立集成的保存提示。

- Rename a Worker directly with Save. Review the edited fields before confirming. Renaming preserves logging, observability and tags.
- Create undeployed Worker versions from a single JavaScript module or a text variable change. Delete unused versions. Manage 12 kinds of Pages bindings separately for production and preview.
- Edit 21 DNS record types. Fixed LOC decimal precision, false conflicts on private routes and stale Access app names.
- Added private hostname routes, Access service tokens, Origin CA revocation, R2 development domain controls, AI Gateway custom domains and log ratings. Improved redirect forms and verification for R2 copies and optional integrations.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.10

- 修复邮件路由将普通转发规则误判为复杂规则、无法保存的问题。规则名称可以留空。
- 编辑后直接点「保存」，核对收件别名、处理方式和启用状态，再点「确认保存」。保存前检查远端变更，提交后重新读取规则核对结果。

- Fixed a bug that blocked edits to standard Email Routing rules. Unnamed rules can keep their names blank.
- Tap Save to review the alias, action and status. CFDeck checks for conflicting edits before saving and reads the rule back afterward.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.9

- R2 的 CORS 和生命周期页面可以直接添加第一条规则。保存前核对影响范围，若桶策略已变化，会提示刷新。
- DNS、Tunnel、Access、邮件路由、Workers 定时触发器、Pages 变量等页面保留新增入口。本机只读时，可以就地查看当前凭证、开启写入，再继续填写。云端权限不变。
- 在「站点 → SSL/TLS」用已有 CSR 申请源站证书。私钥留在服务器上。
- DNS 搜索在「全部域名」下点加号即可选择目标域名。批量操作和导入导出移至「更多操作」。

- Add the first CORS or lifecycle rule from an empty R2 bucket policy. Review the scope before saving. CFDeck checks for changes and reads back the saved policy.
- Create actions stay visible in DNS, Tunnel, Access, Email Routing, Worker Cron triggers, Pages variables and more. Review the active credential and enable local writes without leaving the page. Cloudflare permissions stay unchanged.
- Request an Origin CA certificate from a CSR in Sites → SSL/TLS. Keep the private key on your server.
- In DNS search, tap + under All domains to choose a target domain. Batch actions and import/export are under More actions.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.8

设置新增「软件更新」，也可以在连接账户前从「更多选项」进入。自动检查默认关闭，开启后在使用时每 24 小时检查一次 GitHub 正式版。Mac 自动下载、核验发布签名和安装包，下次启动时备份并替换旧版，也可以立即重启安装。iPhone 和 iPad 可下载并保存 IPA，安装仍需自行签名。

Find Software Update in Settings or More options before connecting an account. Opt in to checks on launch or return to the foreground, at most once every 24 hours. Mac downloads verified updates and keeps a backup when installing at next launch. You can also restart to install immediately. On iPhone and iPad, save the IPA and sign it before installation.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.6

概览的流量图默认汇总当前账户下全部可见域名。点「全部域名」即可直接选择单个域名，切换时复用本次刷新的统计。若有域名未能加载，卡片会标明已统计的域名数量。

The overview starts with traffic across all visible domains in the current account. Choose any domain directly from the same menu. Switching uses the current snapshot, and a coverage count flags incomplete results.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.5

- 概览新增过去 24 个完整小时的流量图、域名到期提醒、隧道状态、Workers 错误与 Pages 部署异常。Mac 侧栏和各端筛选栏随窗口宽度调整。
- DNS 支持跨域名查询、按代理状态筛选、从全部域名直接选择目标添加记录，并可检查公共解析结果。
- 设置新增应用级 HTTP 和 SOCKS5 代理。账户默认只存在本机，可通过 iCloud Drive 或 HTTPS WebDAV 手动同步加密配置，导入后默认只读。
- 新图标适配浅色、深色和系统着色。应用无遥测、无后台轮询。优化网络连接复用、概览数据保留、R2 分页和文件处理。

The dashboard adds hourly traffic charts, renewal reminders, tunnel health and deployment errors. Search and filter DNS across domains or check public DNS answers. Configure an HTTP or SOCKS5 proxy, or opt into manual encrypted sync via iCloud Drive or WebDAV. Accounts imported by sync start read-only. This release also updates the app icon, reuses network connections and moves file preparation off the main thread.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.4

- 在「设置」开启「显示 API 令牌管理」，可分别管理 Cloudflare 账户令牌与用户令牌。支持按站点、账户、用户选择权限，核对允许和拒绝规则，设置有效期、来源 IP，停用、启用、轮换或删除令牌。
- Workers 新增定时触发器、workers.dev 与预览地址开关、日志与标签配置、双版本分流。
- Pages 新增生产与预览变量、密钥、构建设置、Git 分支部署、缓存清理、部署日志与 Functions 兼容性设置。
- 空统计不再误报权限不足，打开模型目录不再发送空搜索参数。

Enable **Show API token management** in Settings to manage Cloudflare account and user tokens. Review permissions, scope, lifetime and IP restrictions before submitting. This release also adds Workers scheduling and traffic splits, Pages environment and build controls, and fixes empty analytics and catalog searches.

[权限指南 / Permissions](https://github.com/barogram/CFDeck/blob/main/docs/token-permissions.md) · [安装说明 / Installation](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md)

- **Mac** · Apple 芯片，macOS 26+。下载 DMG，将 CFDeck 拖入「应用程序」。Mac 版采用临时签名，未经 Apple 公证。Open the DMG on Apple silicon and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized.
- **iPhone / iPad** · iOS / iPadOS 26+。IPA 未签名，安装前需自行签名。Sign the unsigned IPA before installing on a device.
- **SHA256** · Mac 使用 `.dmg.sha256`，iPhone 和 iPad 使用 `SHA256SUMS`。

## v0.0.2 and v0.0.3 (unpublished tags)

The fixes and new features from both tags ship together in v0.0.4.

- 修复概览和 Workers AI 将空统计误报为权限不足的问题。当天没有记录时显示“今日暂无 Workers AI 用量记录”，有数据时显示消耗和剩余免费额度。AI Gateway 和 R2 也会区分没有记录与查询失败。
- 修复打开模型目录或清空搜索时出现的 `7001` 错误。翻页沿用上次提交的关键词，目录加载失败可单独重试。
- 无需重新配置 Token。iPhone 和 iPad 需要系统 26 或更高版本，未签名 IPA 需自行签名后安装。Mac 可通过 Xcode 运行。

Empty Workers AI, AI Gateway and R2 reports now show when no records are available. The model catalog opens and clears searches without error `7001`. You can retry a catalog request independently of inference.

[Installation guide](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md) · Unsigned IPA for iOS and iPadOS 26 or later. Sign before installing on a device.

## v0.0.1

CFDeck for iPhone and iPad, built with SwiftUI. The native edition starts a new version series. Older cross-platform releases retain their tags.

- Connect with an account ID and token, import JSON or launch with environment variables. Local sessions restore without Keychain prompts.
- Manage sites, DNS, TLS, tunnels, Access, R2, redirects and Email Routing. Inspect deployments, manage Workers and Pages, and review AI Gateway and Workers AI usage.
- Switch between Simplified Chinese and English. Mac Catalyst is available from the Xcode project.

**Installation** — The IPA targets iOS and iPadOS 26 or later. It is unsigned and requires signing before installation on standard devices. Verify the download against SHA256SUMS. [Setup guide](https://github.com/barogram/CFDeck/blob/main/docs/getting-started.md).

**中文** — Apple 原生版从 v0.0.1 开始。配置后自动恢复账户，无需钥匙串或额外口令。提供 iOS / iPadOS 26+ 未签名 IPA，普通真机安装前需自行签名。Mac 通过 Xcode 运行。
