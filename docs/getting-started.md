# 安装与账户配置

## 运行

- **Mac** 需要 Apple 芯片和 macOS 26 或更高版本。从 [Releases](https://github.com/barogram/CFDeck/releases/latest) 下载以 `-macOS-arm64.dmg` 结尾的磁盘映像和同名 `.dmg.sha256` 文件，在下载目录执行 `shasum -a 256 -c CFDeck-*-macOS-arm64.dmg.sha256`。校验通过后打开 DMG，将 CFDeck 拖到「应用程序」。如需保留旧版，可先将旧版改名。此版本采用临时签名，未经 Apple 公证。首次打开若被拦截，请先核对来源和校验值，再参照 [Apple 安全打开应用指南](https://support.apple.com/zh-cn/102445) 操作。
- **iPhone / iPad** 需要 iOS 或 iPadOS 26 及以上。到 [Releases](https://github.com/barogram/CFDeck/releases/latest) 下载 IPA 和同一版本的 SHA256SUMS，放在同一目录执行 `shasum -a 256 -c SHA256SUMS`。普通真机要求[有效代码签名](https://support.apple.com/guide/security/app-code-signing-process-sec7c917bf14/web)。未签名 IPA 不能直接点开安装。
- **本机调试** 在 Xcode 中打开 `CFDeck.xcodeproj`，选择 CFDeck 和 iPhone 模拟器、iPad 模拟器或 My Mac (Mac Catalyst)，按 ⌘R。模拟器无需加入付费开发者计划。
- **真机调试** 用 Xcode 打开工程，在 Signing & Capabilities 选择自己的开发团队和可用的 Bundle ID，按 Xcode 提示配对设备、启用开发者模式并运行。个人团队的签名有期限，过期后需重新构建。参见 [Apple 本机运行指南](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)。

## 连接 Cloudflare

在 [Cloudflare 控制台](https://dash.cloudflare.com/) 复制 Account ID，再创建限定资源范围的 [API Token](https://dash.cloudflare.com/profile/api-tokens)。输入这两项，点「连接账户」。默认只读。需要修改资源时，再按[权限指南](token-permissions.md)授权。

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

## 常见操作

- 「DNS 搜索」默认选「全部域名」。输入 `blo` 后回车，可以按域名、类型和代理状态（全部、已代理、仅 DNS）组合筛选。添加记录前先选具体域名，并允许修改资源。记录名支持 `@`、`blog` 与完整域名，嵌套子域请填写完整名称。
- 「服务 → Tunnel」可检查连接、主机名与私网路由。删除前需解除依赖，权限不够时不会跳过检查。
- 「服务 → R2 存储桶」管理桶策略。对象操作另需配置 R2 S3 密钥、默认桶与可选公开域名。
- 「设置 → 显示 API 令牌管理」默认关闭。开启后从「服务 → API 令牌管理」进入。先选「账户令牌」或「用户令牌」，再点加号。可以从 Pages、Workers、DNS 常用权限开始，也可以添加多条策略。每条策略分别选择允许或拒绝、权限组和资源范围。点「下一步」核对授权后再提交。详见[管理凭证要求](token-permissions.md#cloudflare-token-management)。
- 「服务 → Workers」或「已部署脚本」可管理 UTC 定时触发器、公开与预览访问、日志和标签。分流部署会立即改变生产流量。选择两个已有版本并核对百分比后再提交。
- 「服务 → Pages 项目」可区分生产和预览环境的变量与密钥、修改构建设置或发布已连接的 Git 分支。到「构建与部署」选择一次部署，查看阶段与日志。资源绑定目前仅查看。
- Mac 上 ⌘K 打开 DNS 搜索，⌘, 打开设置。
