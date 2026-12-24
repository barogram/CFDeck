# CFDeck 原生重构计划

目标为 iOS 26 和 iPadOS 26，Mac 通过 Mac Catalyst 运行同一套 SwiftUI 功能。Xcode 原生工程不加载 WebView、Rust 或 JavaScript。原生版从 v0.0.1 起独立维护，旧版的 127 个 IPC 命令只用作迁移清单，保留旧源码供比对。以 Apple 平台的未签名 IPA 作为本次打包目标。

## 交互与架构

- 首次打开显示连接页，输入账户 ID 与 Token 即可保存。默认简体中文，支持英文。各账户的密钥、专用 Token、代理和独立服务配置用 CryptoKit 加密写入设备私有目录。启动按环境变量、配置文件、已保存工作区的顺序读取。Mac 支持 ~/.config/cfdeck/config.json，iOS/iPadOS 支持文件导入。恢复上次工作区，断网或拒绝授权时保留本地配置。
- 首页显示当前账户、实时资源摘要、常用操作。按站点串联 DNS、SSL、邮件与路由，按账户组织网络、存储、计算和 AI。iPhone 用原生标签栏和导航栈，iPad / Mac 采用自适应侧栏。系统玻璃保留给导航和可交互控件，正文用系统层级和语义色，兼容深色和动态字号。
- SwiftUI 视图只持有当前资源标识及编辑草稿。独立 Swift 核心管理认证选择、HTTPS 路径、分页、重定向限制、API 响应与写入开关。普通操作提供表单，复杂结构提供有校验的高级编辑。删除或影响线上行为的操作先列出对象供确认。切换账户后不复用旧视图的请求结果。
- 使用 [Cloudflare 官方 OpenAPI](https://github.com/cloudflare/api-schemas)、[权限表](docs/token-permissions.md)、[Apple 玻璃规范](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) 和 [CryptoKit](https://developer.apple.com/documentation/cryptokit)。只向对应服务发送凭证。遇到权限或版本差异时报告错误，不自动改用更宽权限。

## 实施顺序和验收

1. 对照 src-tauri/build.rs、providers 和官方接口，先确认范围、认证、列表结构、可写字段和不适用的操作。检查 Xcode、SDK、模拟器。输出本计划。
2. 建立可直接运行的 CFDeck.xcodeproj、原生导航、账号配置、网络与测试基础。验收首次启动、添加/切换/编辑/删除、重启恢复、读写隔离。
3. 按下表实现业务，逐项对照旧接口，补齐受支持的管理动作。所有页面有加载、空状态、错误重试及刷新。写后重新读服务状态。
4. 以隔离的模拟响应覆盖成功、分页、失败、凭证与误操作边界。若做真实联调仅从获准配置加载凭证，不打印值。生产只读检查不修改任何资源。改删测试只针对本轮新建、前缀为 test-refactor-、响应 ID 和回读名称都匹配的临时资源，结束后复核清理。没有安全前置条件的操作仅做离线契约验证。
5. 构建模拟器和设备版，实际启动，检查界面与日志。执行打包脚本生成 Payload/CFDeck.app，验证 Mach-O 平台、架构、Info.plist、无签名和 SHA256。普通真机须在安装前签名。输出验收报告，记录实测、未经验证项和产物路径。切换官网和发布流程前核实原生包，避免旧流水线发布其他平台的旧代码。

| 业务范围 | 迁移与补全依据 |
|---|---|
| 账户 | 一个账户多 Token、指定产品优先、单独 R2 S3 与可选集成、读写权限、连接检查 |
| 域名 | 区域、全区域搜索、DNS 增删改查/代理/批量/导入导出、证书、TLS 设置、Registrar 到期信息、重定向列表/条目/规则 |
| 网络 | Tunnel 生命周期、连接器、令牌、远程 ingress、DNS 绑定、私网路由、虚拟网络、Access 应用及两种策略 |
| 存储 | R2 桶、CORS、自定义域、对象列举和详情、上传下载/复制/删除、分片、公开链接 |
| 邮件 | 路由状态、目的地址、别名规则、Catch-all、Resend 发信、日志、额度、调度 |
| 计算 | Workers、绑定、版本、路由、部署回滚、Pages 项目、域名、部署重试及回滚 |
| AI | Gateway 管理、路由、版本、日志与统计；Workers AI 模型、Neurons、嵌入与语音转写 |
| 外部网络 | Tailscale/Headscale 设备、路由与出口，Pangolin 站点、资源与目标 |

日志、证书状态、用量、节点在线状态和模型目录按接口提供只读或专用动作。注册域名、扣费和接管系统 VPN 不属于普通资源增删。设备注册需要相应客户端。测试中禁止对既有账号资源执行变更。
