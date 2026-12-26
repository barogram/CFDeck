#if targetEnvironment(macCatalyst)
  import SwiftUI

  struct MacWorkspace: View {
    let account: Account
    @Binding var tab: AppRoute
    let showCloudTokens: Bool
    @Environment(Session.self) private var session
    @Environment(\.locale) private var l
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("sidebarVisible") private var expanded = true
    @State private var floating = false
    @State private var hovered: AppRoute?
    @Namespace private var navigation

    var body: some View {
      GeometryReader { proxy in
        let compact = proxy.size.width < 770
        let sidebarWidth = min(246, max(210, proxy.size.width * 0.18))
        ZStack(alignment: .leading) {
          DashboardBackdrop()
          NavigationStack {
            destination
              .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                  Button(l.t("切换侧边栏", "Toggle sidebar"), systemImage: "sidebar.left") {
                    if compact { floating.toggle() } else { expanded.toggle() }
                  }
                  .keyboardShortcut("s", modifiers: [.control, .command])
                }
              }
          }
          .id(tab).id(session.revision)
          .padding(.leading, !compact && expanded ? sidebarWidth + 12 : 0)
          if compact && floating {
            Color.black.opacity(0.18).ignoresSafeArea().onTapGesture { floating = false }
          }
          if compact ? floating : expanded {
            sidebar.frame(width: sidebarWidth)
              .glassEffect(.regular, in: .rect(cornerRadius: 28))
              .padding(.vertical, 10).padding(.leading, 10)
              .transition(.move(edge: .leading).combined(with: .opacity))
          }
        }
        .animation(reduceMotion ? nil : .snappy, value: expanded)
        .animation(reduceMotion ? nil : .snappy, value: floating)
        .onChange(of: compact) { floating = false }
      }
      .onChange(of: showCloudTokens) {
        if !showCloudTokens && tab == .tool(.tokens) { tab = .settings }
      }
    }

    @ViewBuilder private var destination: some View {
      switch tab {
      case .overview: Overview(account: account)
      case .services: Services(account: account).id(showCloudTokens)
      case .settings: Settings()
      case .tool(let tool): tool.destination(account)
      }
    }

    private var sidebar: some View {
      VStack(spacing: 8) {
        HStack(spacing: 10) {
          Image("Mark").resizable().frame(width: 32, height: 32).clipShape(.rect(cornerRadius: 9))
          Text("CFDeck").font(.title2.bold())
          Spacer()
        }.padding(.horizontal, 12).padding(.vertical, 10)
        ScrollView {
          VStack(alignment: .leading, spacing: 3) {
            row(.overview, l.t("概览", "Overview"), "square.grid.2x2.fill")
            row(.services, l.t("全部服务", "All services"), "square.stack.3d.up.fill")
            row(.tool(.dns), l.t("DNS 搜索", "DNS search"), "magnifyingglass")
            group(
              l.t("域名与网络", "Domains & network"),
              [.resource(.zones), .tunnel, .access, .mail, .redirects])
            group(
              l.t("计算与存储", "Compute & storage"),
              [
                .resource(.workers), .resource(.pages), .resource(.buckets), .resource(.gateways),
                .ai,
              ])
            if showCloudTokens { group(l.t("访问管理", "Access"), [.tokens]) }
            let connected = Integration.allCases.filter {
              $0 != .r2 && account.connections[$0] != nil
            }
            if !connected.isEmpty {
              group(l.t("集成", "Integrations"), connected.map(Tool.integration))
            }
          }
        }
        .scrollIndicators(.hidden)
        Divider().padding(.horizontal, 10)
        row(.settings, l.t("设置", "Settings"), "gearshape")
      }.padding(12)
    }

    private func group(_ title: String, _ tools: [Tool]) -> some View {
      Group {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          .padding(.leading, 13).padding(.top, 14).padding(.bottom, 4)
        ForEach(tools) { tool in row(.tool(tool), tool.title(l), tool.icon) }
      }
    }

    private func row(_ route: AppRoute, _ title: String, _ icon: String) -> some View {
      let selected = tab == route || (route == .tool(.resource(.zones)) && tab == .tool(.resource(.registrar)))
      return Button {
        floating = false
        tab = route
      } label: {
        HStack(spacing: 10) {
          Image(systemName: icon).frame(width: 22).foregroundStyle(
            selected ? Color.orange : .secondary)
          Text(title).font(.body.weight(selected ? .semibold : .regular)).lineLimit(1)
          Spacer(minLength: 0)
          if route == .tool(.dns) || route == .settings {
            Text(route == .settings ? "⌘," : "⌘K").font(.caption).foregroundStyle(.secondary)
          }
        }
        .padding(.horizontal, 12).frame(minHeight: 36)
        .background {
          if selected {
            Capsule().fill(.orange.opacity(0.16))
              .overlay(Capsule().strokeBorder(.orange.opacity(0.26), lineWidth: 0.8))
              .matchedGeometryEffect(id: "selection", in: navigation)
          } else if hovered == route {
            Capsule().fill(.primary.opacity(0.06))
          }
        }
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .onHover { inside in hovered = inside ? route : nil }
      .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: tab)
      .accessibilityAddTraits(selected ? .isSelected : [])
    }
  }
#endif
