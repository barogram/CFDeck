import Foundation

extension Resource {
  var singular: (String, String) {
    switch self {
    case .workers: return ("Worker", "Worker")
    case .pages: return ("Pages 项目", "Pages project")
    case .zones: return ("站点", "site")
    case .buckets: return ("R2 存储桶", "R2 bucket")
    case .workerDomains, .bucketDomains, .pageDomains, .gatewayDomains:
      return ("自定义域名", "custom domain")
    case .workerRoutes: return ("Worker 路由", "Worker route")
    case .gateways: return ("AI 网关", "AI Gateway")
    case .logs: return ("日志评分", "log rating")
    case .routes: return ("动态路由", "dynamic route")
    case .routeVersions: return ("路由版本", "route version")
    case .aliases: return ("模型别名", "model alias")
    case .secrets: return ("加密变量", "secret")
    case .registrar: return ("续费设置", "renewal settings")
    default: return label
    }
  }

  func fieldName(_ key: String) -> (String, String) {
    if key == "name" {
      switch self {
      case .workers, .scripts: return ("Worker 名称", "Worker name")
      case .pages: return ("Pages 项目名称", "Pages project name")
      case .zones: return ("站点域名", "Site domain")
      case .buckets: return ("存储桶名称", "Bucket name")
      case .registrar, .pageDomains: return ("域名", "Domain")
      case .routes: return ("路由名称", "Route name")
      case .aliases: return ("模型别名", "Model alias")
      case .secrets: return ("变量名", "Binding name")
      default: return ("名称", "Name")
      }
    }
    if key == "id" {
      switch self {
      case .workers: return ("Worker ID", "Worker ID")
      case .scripts: return ("脚本名称", "Script name")
      case .pages: return ("项目 ID", "Project ID")
      case .zones: return ("域名 ID", "Zone ID")
      case .gateways: return ("网关 ID", "Gateway ID")
      case .versions: return ("版本 ID", "Version ID")
      case .pageBuilds, .deployments: return ("部署 ID", "Deployment ID")
      default: return ("资源 ID", "Resource ID")
      }
    }
    return Self.labels[key] ?? (key, key)
  }

  private static let labels: [String: (String, String)] = [
    "version_id": ("版本 ID", "Version ID"), "deployment_id": ("部署 ID", "Deployment ID"),
    "type": ("类型", "Type"), "status": ("状态", "Status"), "zone_id": ("域名 ID", "Zone ID"),
    "name_servers": ("名称服务器", "Name servers"),
    "original_name_servers": ("原名称服务器", "Original name servers"),
    "paused": ("暂停 Cloudflare", "Pause Cloudflare"), "auto_renew": ("自动续费", "Auto renewal"),
    "registry_expires_at": ("注册到期时间", "Registration expires"), "expires_at": ("到期时间", "Expires"),
    "domain": ("域名", "Domain"), "domain_name": ("注册域名", "Registered domain"),
    "hostname": ("主机名", "Hostname"),
    "enabled": ("启用状态", "Enabled"), "minTLS": ("最低 TLS 版本", "Minimum TLS"),
    "location": ("存储位置", "Location"),
    "storage_class": ("默认存储类型", "Default storage class"), "service": ("Worker 名称", "Worker name"),
    "environment": ("部署环境", "Environment"), "pattern": ("路由模式", "Route pattern"),
    "script": ("脚本名称", "Script name"), "production_branch": ("生产分支", "Production branch"),
    "subdomain": ("子域名", "Subdomain"), "domains": ("已绑定域名", "Connected domains"),
    "url": ("访问地址", "URL"), "latest_stage": ("最近构建阶段", "Latest build stage"),
    "strategy": ("分流方式", "Traffic strategy"), "versions": ("版本与流量", "Versions and traffic"),
    "number": ("版本号", "Version number"), "cache_ttl": ("缓存时间（秒）", "Cache TTL (seconds)"),
    "cache_invalidate_on_update": ("更新时清理缓存", "Invalidate cache on update"),
    "collect_logs": ("记录日志", "Collect logs"), "authentication": ("要求鉴权", "Require authentication"),
    "rate_limiting_interval": ("限流间隔（秒）", "Rate limit interval (seconds)"),
    "rate_limiting_limit": ("限流请求数", "Rate limit count"), "models": ("模型列表", "Models"),
    "elements": ("路由元素", "Route elements"), "created_on": ("创建时间", "Created"),
    "created_at": ("创建时间", "Created"), "modified_on": ("修改时间", "Modified"),
    "updated_on": ("更新时间", "Updated"), "updated_at": ("更新时间", "Updated"),
    "modified_at": ("修改时间", "Modified"), "deployed_on": ("部署时间", "Deployed"),
    "provider": ("模型提供商", "Provider"), "model": ("模型", "Model"),
    "status_code": ("响应状态码", "HTTP status"),
    "feedback": ("反馈", "Feedback"), "score": ("评分", "Score"),
    "cached": ("命中缓存", "Cache hit"), "duration": ("耗时（毫秒）", "Duration (ms)"),
    "tokens_in": ("输入 Token", "Input tokens"), "tokens_out": ("输出 Token", "Output tokens"),
    "cost": ("费用", "Cost"), "success": ("请求成功", "Request succeeded"),
    "tags": ("标签", "Tags"), "logpush": ("日志推送", "Logpush"),
    "observability": ("可观测性", "Observability"),
    "previews_enabled": ("预览地址", "Preview URLs"),
    "compatibility_date": ("兼容日期", "Compatibility date"),
    "main_module": ("入口模块", "Entry module"), "cname_target": ("CNAME 目标", "CNAME target"),
    "byok_only": ("仅使用自带密钥", "Customer keys only"), "zdr": ("零数据保留", "Zero data retention"),
  ]
}
