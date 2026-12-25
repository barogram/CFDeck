# Changelog

## v0.0.2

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
