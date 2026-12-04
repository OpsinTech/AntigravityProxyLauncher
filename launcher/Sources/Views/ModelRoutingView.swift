import SwiftUI

struct ModelRoutingView: View {
    @EnvironmentObject private var appState: LauncherAppState
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isRestarting = false

    @State private var isModelRoutingExpanded = true
    @State private var isProvidersExpanded = true
    @State private var isRoutingRulesExpanded = true
    @State private var isLLMRouterExpanded = true

    private var isModelRoutingEnabled: Bool {
        appState.proxyConfigDraft.mitm?.modelRoutingEnabled ?? false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LauncherTheme.sectionSpacing) {
                headerSection

                if isModelRoutingEnabled {
                    modelRoutingBusinessSection
                    llmRouterSection
                    controlSection
                } else {
                    disabledBanner
                }
                Spacer()
            }
            .padding(LauncherTheme.pagePadding)
        }
        .background(LauncherTheme.canvasBackground)
        .onAppear {
            appState.loadProxyConfigIfNeeded()
            appState.loadModelRoutingConfigIfNeeded()
        }
    }

    private var disabledBanner: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.purple.opacity(0.10))
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.purple.opacity(0.85))
            }
            .frame(width: 58, height: 58)

            Text("模型映射未启用")
                .font(.system(size: 16, weight: .semibold))
            Text("请先在「代理设置」中开启「模型映射」开关，然后再配置映射规则。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button("前往代理设置") {
                appState.selectedTab = .proxySettings
            }
            .primaryActionStyle()
            .padding(.top, 2)
        }
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
        .cardStyle()
    }

    // MARK: - Header

    private var headerSection: some View {
        LauncherPageHeader(
            icon: "arrow.triangle.branch",
            iconColor: .purple,
            title: "模型映射 (Model Routing)",
            subtitle: "配置模型转译规则，将目标应用的 AI 接口请求无缝映射到第三方兼容提供商。",
            trailing: {
                HStack(spacing: 8) {
                    StatusDotBadge(
                        text: isModelRoutingEnabled ? "已启用" : "未启用",
                        color: isModelRoutingEnabled ? .purple : .secondary
                    )
                }
            }
        )
    }

    // MARK: - 模型路由业务配置（接口厂家 + 映射规则 合并为一个大卡片）

    private var modelRoutingBusinessSection: some View {
        let enabledProvidersCount = appState.modelRoutingConfig.providers.filter(\.enabled).count
        let totalProvidersCount = appState.modelRoutingConfig.providers.count
        let rulesCount = appState.modelRoutingConfig.routingRules.count
        let currentRules = appState.modelRoutingConfig.routingRules

        return CollapsibleCard(
            icon: "arrow.triangle.2.circlepath",
            accentColor: .green,
            title: "模型路由配置",
            subtitle: "配置第三方 API 接口厂家及源模型至目标模型的映射规则",
            badgeText: "\(enabledProvidersCount)/\(totalProvidersCount) 厂家 · \(rulesCount) 规则",
            isExpanded: $isModelRoutingExpanded
        ) {
            VStack(alignment: .leading, spacing: 18) {
                // 子区 1：接口厂家配置
                SubCollapsibleSection(
                    icon: "rectangle.stack.badge.person.crop",
                    accentColor: .green,
                    title: "接口厂家配置",
                    description: "勾选启用的目标厂家，并分别设定对应的 API 接入点（Endpoint）和密钥（API Key）。超过两行可向下滚动查看更多。",
                    badgeText: "\(enabledProvidersCount) 启用",
                    isExpanded: $isProvidersExpanded
                ) {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                            ForEach($appState.modelRoutingConfig.providers) { $provider in
                                ProviderCard(provider: $provider)
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                    }
                    .frame(maxHeight: 520)
                    .padding(.top, 4)
                }

                Divider()
                    .opacity(0.5)

                // 子区 2：模型路由映射规则
                SubCollapsibleSection(
                    icon: "arrow.left.arrow.right",
                    accentColor: .orange,
                    title: "模型路由映射规则",
                    description: "配置需要转译的源模型，选择目标服务商和模型；「上下文窗口 / 最大输出」填目标模型的真实值，代理会据此改写模型目录，让客户端按真实窗口压缩上下文（留空则沿用内置窗口，小模型可能永远不触发压缩）。规则存在即生效，删除即停止映射。",
                    badgeText: "\(rulesCount) 条规则",
                    isExpanded: $isRoutingRulesExpanded
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        // Header labels
                        HStack(spacing: 8) {
                            Text("源模型匹配名称")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 140, alignment: .leading)
                            Spacer().frame(width: 20)
                            Text("目标服务商")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text("映射目标模型")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 170, alignment: .leading)
                            Text("上下文窗口")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 96, alignment: .leading)
                                .help("客户端按这个窗口排布上下文并决定何时压缩；填目标模型的真实窗口，留空沿用内置值")
                            Text("最大输出")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 84, alignment: .leading)
                                .help("客户端给输出留的 token 额度；留空沿用内置值")
                            Spacer().frame(width: 24)
                        }
                        .padding(.horizontal, 8)

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach($appState.modelRoutingConfig.routingRules) { $rule in
                                let ruleID = $rule.wrappedValue.id
                                RoutingRuleRow(
                                    rule: $rule,
                                    allProviders: appState.modelRoutingConfig.providers,
                                    onDelete: {
                                        appState.modelRoutingConfig.routingRules.removeAll { $0.id == ruleID }
                                    }
                                )
                                if ruleID != currentRules.last?.id {
                                    Divider().opacity(0.4)
                                }
                            }

                            Button(action: {
                                let newRule = ModelRoutingConfig.RoutingRule(
                                    sourceModelPattern: "",
                                    sourceDisplayName: "新规则",
                                    sourceType: "google",
                                    targetProviderID: nil,
                                    targetModel: nil,
                                    enabled: true
                                )
                                appState.modelRoutingConfig.routingRules.append(newRule)
                            }) {
                                HStack(spacing: 6) {
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                    Text("添加规则")
                                    Spacer()
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                                        .foregroundStyle(.secondary.opacity(0.5))
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                        .innerPanelStyle()
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - LLMRouter Section

    private var llmRouterSection: some View {
        let hasLLMRouterRules = appState.modelRoutingConfig.routingRules.contains { $0.targetProviderID == LLMRouterProviderID }
        let isRouterEnabled = appState.modelRoutingConfig.llmRouter?.enabled ?? false
        let ruleCount = appState.modelRoutingConfig.llmRouter?.rules.count ?? 0

        return CollapsibleCard(
            icon: "shuffle",
            accentColor: .purple,
            title: "LLM Router（关键词路由）",
            subtitle: "根据请求 Prompt 关键词，智能分流路由至不同目标模型",
            badgeText: isRouterEnabled ? "已启用 · \(ruleCount) 规则" : "未开启",
            isExpanded: $isLLMRouterExpanded,
            headerTrailing: {
                Toggle("", isOn: Binding(
                    get: { appState.modelRoutingConfig.llmRouter?.enabled ?? false },
                    set: { isOn in
                        if isOn {
                            if appState.modelRoutingConfig.llmRouter == nil {
                                appState.modelRoutingConfig.llmRouter = ModelRoutingConfig.LLMRouterConfig()
                            }
                            appState.modelRoutingConfig.llmRouter?.enabled = true
                        } else {
                            appState.modelRoutingConfig.llmRouter?.enabled = false
                        }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }
        ) {
            VStack(alignment: .leading, spacing: 16) {
                if !hasLLMRouterRules {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                        Text("在上方「模型路由映射规则」中将目标服务商选择为「LLM Router」后，请求将进入关键词路由子系统。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else if !isRouterEnabled {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("已有规则映射到 LLM Router，但尚未开启此功能开关。开启后将按关键词分流。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.purple)
                        Text("根据请求 Prompt 中的关键词自动匹配并路由至目标模型；未命中时使用下方默认模型。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if isRouterEnabled {
                    // Default model section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("默认模型（未命中关键词时使用）")
                            .font(.caption)
                            .bold()
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            Picker("默认厂家", selection: Binding(
                                get: { appState.modelRoutingConfig.llmRouter?.defaultProviderID ?? "" },
                                set: { newID in
                                    appState.modelRoutingConfig.llmRouter?.defaultProviderID = newID
                                    if let p = appState.modelRoutingConfig.providers.first(where: { $0.id == newID && $0.enabled }),
                                       !p.models.isEmpty {
                                        appState.modelRoutingConfig.llmRouter?.defaultModel = p.models[0]
                                    } else {
                                        appState.modelRoutingConfig.llmRouter?.defaultModel = ""
                                    }
                                }
                            )) {
                                Text("选择厂家").tag("")
                                ForEach(appState.modelRoutingConfig.providers.filter(\.enabled)) { p in
                                    Text(p.name).tag(p.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 160)

                            let defaultPID = appState.modelRoutingConfig.llmRouter?.defaultProviderID ?? ""
                            if let provider = appState.modelRoutingConfig.providers.first(where: { $0.id == defaultPID && $0.enabled }) {
                                Picker("默认模型", selection: Binding(
                                    get: { appState.modelRoutingConfig.llmRouter?.defaultModel ?? "" },
                                    set: { appState.modelRoutingConfig.llmRouter?.defaultModel = $0 }
                                )) {
                                    Text("选择模型").tag("")
                                    ForEach(provider.models, id: \.self) { m in
                                        Text(m).tag(m)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 200)
                            } else {
                                Spacer().frame(width: 200)
                            }
                        }
                        .padding(10)
                        .background(LauncherTheme.insetBackground)
                        .clipShape(RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius)
                                .stroke(LauncherTheme.subtleBorder, lineWidth: 1)
                        )
                    }

                    Divider()
                        .opacity(0.5)

                    // Keyword rules
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关键词路由规则")
                            .font(.caption)
                            .bold()
                            .foregroundStyle(.secondary)

                        // Header
                        HStack(spacing: 8) {
                            Text("关键词（逗号分隔）")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 200, alignment: .leading)
                            Text("匹配模式")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 90, alignment: .leading)
                            Text("目标厂家")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 120, alignment: .leading)
                            Text("目标模型")
                                .font(.caption)
                                .bold()
                                .foregroundStyle(.secondary)
                                .frame(width: 160, alignment: .leading)
                            Spacer().frame(width: 24)
                        }
                        .padding(.horizontal, 8)

                        VStack(alignment: .leading, spacing: 6) {
                            let rulesBinding = Binding<[ModelRoutingConfig.LLMRouterRule]>(
                                get: { appState.modelRoutingConfig.llmRouter?.rules ?? [] },
                                set: { appState.modelRoutingConfig.llmRouter?.rules = $0 }
                            )
                            let currentRules = appState.modelRoutingConfig.llmRouter?.rules ?? []
                            ForEach(rulesBinding) { $rule in
                                let ruleID = $rule.wrappedValue.id
                                LLMRouterRuleRow(
                                    rule: $rule,
                                    allProviders: appState.modelRoutingConfig.providers,
                                    onDelete: {
                                        appState.modelRoutingConfig.llmRouter?.rules.removeAll { $0.id == ruleID }
                                    }
                                )
                                if ruleID != currentRules.last?.id {
                                    Divider().opacity(0.3)
                                }
                            }

                            Button(action: {
                                appState.modelRoutingConfig.llmRouter?.rules.append(
                                    ModelRoutingConfig.LLMRouterRule()
                                )
                            }) {
                                HStack(spacing: 6) {
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                    Text("添加关键词规则")
                                    Spacer()
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                                        .foregroundStyle(.secondary.opacity(0.5))
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                        .innerPanelStyle()
                    }
                }
            }
        }
    }

    // MARK: - Control Section

    private var controlSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button(action: {
                    appState.modelRoutingConfig = .default
                    statusMessage = "已恢复默认映射规则，请点击保存并应用配置。"
                }) {
                    ButtonLabel(icon: "arrow.counterclockwise", text: "恢复默认")
                }
                .secondaryActionStyle()

                Button(action: { saveConfig() }) {
                    if isRestarting {
                        HStack(spacing: 3) {
                            ProgressView().scaleEffect(0.7).frame(width: 14, height: 14)
                            Text("重启代理中...").font(.system(size: 11, weight: .bold))
                        }
                    } else {
                        ButtonLabel(icon: "square.and.arrow.down", text: "保存并应用")
                    }
                }
                .primaryActionStyle()
                .disabled(isRestarting)

                // 热重载已经在上面这条路径里覆盖了绝大多数情况；这里保留一个显式
                // 重启入口，改了上游代理之类必须重启才生效的设置时用得上。
                Button(action: { restartGateway() }) {
                    ButtonLabel(icon: "arrow.triangle.2.circlepath", text: "重启网关")
                }
                .secondaryActionStyle()
                .disabled(isRestarting)

                Spacer()
            }

            if let message = statusMessage {
                InlineBannerView(style: .success, message: message)
            }
            if let error = errorMessage {
                InlineBannerView(style: .danger, message: error)
            }

            Text("保存并应用会通过 SIGHUP 让网关热重载路由规则：配置立即生效，网关进程不重启，正在进行的对话不会中断。只有网关未运行时才退回重启流程。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
                .opacity(0.5)

            HStack(spacing: 8) {
                Image(systemName: "doc.text.fill")
                    .foregroundStyle(.secondary)
                Text("模型映射配置文件: \(ModelRoutingService().configPath())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                .fill(LauncherTheme.cardBackground)
                .shadow(color: Color.black.opacity(0.045), radius: 8, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                .strokeBorder(LauncherTheme.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private func saveConfig() {
        appState.saveCurrentModelRoutingConfig()

        if let err = appState.modelRoutingErrorMessage {
            errorMessage = "保存失败: \(err)"
            statusMessage = nil
            appState.showToast("路由配置保存失败：\(err)", kind: .failure)
            return
        }

        errorMessage = nil
        statusMessage = nil

        // 优先热重载：网关收到 SIGHUP 后原地重建 provider 与路由规则，
        // 正在进行的 SSE 流不会被切断，也不需要 1~2 秒的端口空窗。
        if ProxyManager.shared.reloadGatewayRouting() {
            isRestarting = true
            appState.showToast("路由规则已保存，正在确认网关热重载…", kind: .info, duration: 3)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let ok = ProxyManager.shared.healthCheck()
                isRestarting = false
                if ok {
                    statusMessage = "路由规则已保存并热重载生效（网关未重启，对话不中断）。"
                    appState.showToast("路由规则已热重载生效", kind: .success)
                } else {
                    errorMessage = "热重载后健康检查失败，请到「偏好设置 → 重启网关」重试。"
                    appState.showToast("热重载后 18081 无响应，请重启网关", kind: .failure)
                }
                clearResultAfterDelay()
            }
            return
        }

        // 退路：网关没在跑时回到重启流程。
        isRestarting = true
        appState.showToast("网关未运行，正在重启后应用路由…", kind: .info, duration: 4)
        ProxyManager.shared.restartProxy(reason: "routing rules saved") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let ok = ProxyManager.shared.healthCheck()
                isRestarting = false
                if ok {
                    statusMessage = "路由规则已保存，代理已重启生效。"
                    appState.showToast("路由规则已保存，网关已重启生效", kind: .success)
                } else {
                    errorMessage = "代理重启后健康检查失败，请检查端口 18081。"
                    appState.showToast("代理重启后 18081 无响应", kind: .failure)
                }
                clearResultAfterDelay()
            }
        }
    }

    /// 显式重启网关，并把结果写进行内结论和全局提示。
    private func restartGateway() {
        guard !isRestarting else { return }
        isRestarting = true
        statusMessage = nil
        errorMessage = nil
        appState.showToast("正在重启网关…", kind: .info, duration: 3)

        ProxyManager.shared.restartGatewayManually { outcome in
            isRestarting = false
            switch outcome {
            case .healthy:
                statusMessage = "网关已重启，18081 健康检查通过，最新路由已生效。"
                appState.showToast("网关已重启并可用", kind: .success)
            case .unhealthy:
                errorMessage = "网关未在预期时间内监听 18081，请查看诊断页日志。"
                appState.showToast("网关重启失败：18081 无响应", kind: .failure)
            case .alreadyStarting:
                errorMessage = "网关正在启动中，请稍后再试。"
                appState.showToast("网关正在启动中，请稍后再试", kind: .info)
            }
            clearResultAfterDelay()
        }
    }

    /// 行内结论保留 8 秒后淡出；同时弹出的全局提示由 LauncherAppState 自行倒计时。
    private func clearResultAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            statusMessage = nil
            errorMessage = nil
        }
    }
}

// MARK: - Collapsible Card

struct CollapsibleCard<HeaderTrailing: View, Content: View>: View {
    let icon: String
    let accentColor: Color
    let title: String
    let subtitle: String?
    let badgeText: String?
    @Binding var isExpanded: Bool
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content

    @State private var isHeaderHovered = false

    init(
        icon: String,
        accentColor: Color,
        title: String,
        subtitle: String? = nil,
        badgeText: String? = nil,
        isExpanded: Binding<Bool>,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.icon = icon
        self.accentColor = accentColor
        self.title = title
        self.subtitle = subtitle
        self.badgeText = badgeText
        self._isExpanded = isExpanded
        self.headerTrailing = headerTrailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(spacing: 12) {
                // Icon squircle badge
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(accentColor.opacity(0.14))
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                .frame(width: 32, height: 32)

                // Title + Subtitle
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.primary)

                        if let badge = badgeText, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(accentColor.opacity(0.12))
                                .foregroundStyle(accentColor)
                                .clipShape(Capsule())
                        }
                    }

                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                // Extra trailing controls (e.g. LLM Router Toggle switch)
                headerTrailing()

                // Chevron icon
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                    .fill(isHeaderHovered ? Color.primary.opacity(0.035) : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isExpanded.toggle()
                }
            }
            .onHover { hovering in
                isHeaderHovered = hovering
            }

            // Body content when expanded
            if isExpanded {
                Divider()
                    .opacity(0.5)

                VStack(alignment: .leading, spacing: 16) {
                    content()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                .fill(LauncherTheme.cardBackground)
                .shadow(color: Color.black.opacity(0.045), radius: 8, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                .strokeBorder(accentColor.opacity(0.22), lineWidth: 1)
        )
    }
}

// MARK: - Sub Collapsible Section

struct SubCollapsibleSection<Content: View>: View {
    let icon: String
    let accentColor: Color
    let title: String
    let description: String?
    let badgeText: String?
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Sub-header clickable
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                if let badge = badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.1))
                        .foregroundStyle(accentColor)
                        .clipShape(Capsule())
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isHovered ? Color.primary.opacity(0.045) : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }
            .onHover { hovering in
                isHovered = hovering
            }

            if isExpanded {
                if let desc = description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                }

                content()
                    .padding(.horizontal, 2)
            }
        }
    }
}

// MARK: - Provider Card

struct ProviderCard: View {
    @Binding var provider: ModelRoutingConfig.ProviderConfig

    @State private var isTesting = false
    @State private var testResult: String?
    @State private var testOK = false
    private let modelService = ModelListService()

    // Local model servers (ollama / vllm / llama.cpp) may not need an API key,
    // so only the endpoint is required to run a connectivity test.
    private var canTest: Bool { !provider.apiEndpoint.isEmpty }

    private var providerWebsite: URL? {
        switch provider.id {
        case "deepseek":    return URL(string: "https://platform.deepseek.com/api_keys")
        case "ofox":        return URL(string: "https://app.ofox.ai/")
        case "codebuddy":   return URL(string: "https://www.codebuddy.cn/")
        case "tokenrouter": return URL(string: "https://www.tokenrouter.com/docs/tokenrouter-feature-guide/")
        case "openrouter":  return URL(string: "https://openrouter.ai/keys")
        default:
            // 本地服务模板 id 形如 "local-ollama-xxxx"，按前缀匹配官网
            if provider.id.hasPrefix("local-ollama") { return URL(string: "https://ollama.com") }
            if provider.id.hasPrefix("local-vllm") { return URL(string: "https://docs.vllm.ai") }
            if provider.id.hasPrefix("local-lmstudio") { return URL(string: "https://lmstudio.ai") }
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(provider.name)
                    .font(.headline)
                    .foregroundStyle(provider.enabled ? .primary : .secondary)
                if let url = providerWebsite {
                    Button(action: { NSWorkspace.shared.open(url) }) {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .iconButtonStyle()
                    .help("打开 \(provider.name) 官网")
                    .disabled(!provider.enabled)
                }
                Spacer()
                Toggle("", isOn: $provider.enabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            // 表单始终渲染，保持卡片大小一致；关闭时整体置灰且不可编辑
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("接入点")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)
                    TextField("api.provider.com", text: $provider.apiEndpoint)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))
                        .disabled(!provider.enabled)
                        .onChange(of: provider.apiEndpoint) { _ in clearTestResult() }
                }

                HStack(spacing: 8) {
                    Text("API Key")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)
                    SecureField("sk-xxxx", text: $provider.apiKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))
                        .disabled(!provider.enabled)
                        .onChange(of: provider.apiKey) { _ in clearTestResult() }
                }

                HStack(spacing: 8) {
                    Text("API 路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)
                    TextField("/v1/chat/completions", text: Binding(
                        get: { provider.options["api_path"] ?? "" },
                        set: { newValue in
                            if newValue.isEmpty {
                                provider.options.removeValue(forKey: "api_path")
                            } else {
                                provider.options["api_path"] = newValue
                            }
                            clearTestResult()
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                    .disabled(!provider.enabled)
                }

                HStack(spacing: 8) {
                    Text(" ")
                        .frame(width: 50, alignment: .leading)
                    Toggle("自动同步可用模型", isOn: Binding(
                        get: { provider.options["auto_models"] == "true" },
                        set: { newValue in
                            if newValue {
                                provider.options["auto_models"] = "true"
                            } else {
                                provider.options.removeValue(forKey: "auto_models")
                            }
                            clearTestResult()
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .disabled(!provider.enabled)
                    .help("启动或测试时自动从接口获取最新模型列表")
                }

                HStack(spacing: 8) {
                    Text(" ")
                        .frame(width: 50, alignment: .leading)
                    Toggle("提示词兼容模式", isOn: Binding(
                        get: { provider.options["sanitize_system_prompt"] == "true" },
                        set: { newValue in
                            if newValue {
                                provider.options["sanitize_system_prompt"] = "true"
                            } else {
                                provider.options.removeValue(forKey: "sanitize_system_prompt")
                            }
                            clearTestResult()
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .disabled(!provider.enabled)
                    .help("把 system 指令原样移到 user 消息，绕过上游对第三方客户端的指纹校验。CodeBuddy / WorkBuddy 遇到「Illegal API invocation from an unapproved channel」时打开；其他 provider 无需开启")
                }

                // Test connection + fetch models + inline result
                HStack(spacing: 8) {
                    Text(" ")
                        .frame(width: 50, alignment: .leading)

                    Button(action: { testConnection() }) {
                        if isTesting {
                            HStack(spacing: 3) {
                                ProgressView().scaleEffect(0.7).frame(width: 14, height: 14)
                                Text("测试中...").font(.system(size: 11, weight: .bold))
                            }
                        } else {
                            ButtonLabel(icon: "play.circle", text: "测试连接")
                        }
                    }
                    .primaryActionStyle()
                    .disabled(!canTest || !provider.enabled || isTesting)
                    .help("验证 API 连通性并获取可用模型列表")

                    if let result = testResult {
                        HStack(spacing: 4) {
                            Image(systemName: testOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .font(.system(size: 10))
                            Text(result)
                                .font(.system(size: 10))
                                .lineLimit(1)
                        }
                        .foregroundStyle(testOK ? .green : .red)
                    }

                    Spacer()
                }
            }
            .opacity(provider.enabled ? 1 : 0.55)
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
                .fill(provider.enabled ? LauncherTheme.cardBackground : LauncherTheme.insetBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
                .strokeBorder(
                    provider.enabled ? Color.green.opacity(0.30) : LauncherTheme.subtleBorder,
                    lineWidth: 1
                )
        )
        .animation(.easeInOut(duration: 0.2), value: provider.enabled)
    }

    private func clearTestResult() {
        testResult = nil
        testOK = false
    }

    /// Derive the models listing path from the chat completions api_path.
    private var modelsPath: String {
        if let apiPath = provider.options["api_path"], !apiPath.isEmpty {
            var parts = apiPath.split(separator: "/")
            if parts.count >= 2, parts.suffix(2).joined(separator: "/") == "chat/completions" {
                parts.removeLast(2)
                return "/" + parts.joined(separator: "/") + "/models"
            }
            if parts.count >= 1 {
                parts.removeLast()
                return "/" + parts.joined(separator: "/") + "/models"
            }
        }
        return "/v1/models"
    }

    private var authHeader: String {
        provider.options["auth_header"] ?? "Authorization"
    }

    private var authPrefix: String {
        provider.options["auth_prefix"] ?? "Bearer "
    }

    private var extraHeaders: [String: String] {
        guard let raw = provider.options["extra_headers"], !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let headers = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return [:]
        }
        return headers
    }

    private func testConnection() {
        guard canTest else { return }
        isTesting = true
        testResult = nil
        Task {
            do {
                let models = try await modelService.fetchModels(
                    endpoint: provider.apiEndpoint,
                    apiKey: provider.apiKey,
                    modelsPath: modelsPath,
                    authHeader: authHeader,
                    authPrefix: authPrefix,
                    extraHeaders: extraHeaders
                )
                await MainActor.run {
                    provider.models = models
                    testOK = true
                    testResult = "连接成功，已获取 \(models.count) 个模型"
                    isTesting = false
                }
            } catch let error as ModelListService.ModelListError {
                if case .httpError(404) = error {
                    let apiPath = provider.options["api_path"] ?? "/v1/chat/completions"
                    let result = await modelService.probeEndpoint(
                        endpoint: provider.apiEndpoint,
                        apiKey: provider.apiKey,
                        apiPath: apiPath,
                        authHeader: authHeader,
                        authPrefix: authPrefix,
                        extraHeaders: extraHeaders
                    )
                    await MainActor.run {
                        testOK = result.ok
                        if result.ok {
                            let modelCount = provider.models.count
                            if modelCount > 0 {
                                testResult = "连通性正常，已有 \(modelCount) 个预置模型。模型列表接口不可用(404)"
                            } else {
                                testResult = "连通性正常，但模型列表接口不可用(404)，请手动填写模型名称"
                            }
                        } else {
                            testResult = result.message
                        }
                        isTesting = false
                    }
                } else {
                    await MainActor.run {
                        testOK = false
                        testResult = "连接失败: \(error.localizedDescription)"
                        isTesting = false
                    }
                }
            } catch {
                await MainActor.run {
                    testOK = false
                    testResult = "连接失败: \(error.localizedDescription)"
                    isTesting = false
                }
            }
        }
    }
}

// MARK: - Source Models

private struct SourceModel: Identifiable {
    let pattern: String
    let displayName: String
    var id: String { pattern }
}

/// 映射规则可选的「源模型」候选（App 内部发起的模型名称）。
/// 与 `GeminiBuiltinModels`（2026-11-23 按官方文档与 App v2.34.0 模型表核对的清单）保持同步。
/// 这里统一使用不带档位后缀的「家族名」作为匹配模式：底层 `FindMatchingRule` 走子串匹配，
/// 因此 `claude-sonnet-5-5` 可覆盖 `claude-sonnet-5-5-low/medium/high/max` 全部档位。
private let sourceModels: [SourceModel] = [
    .init(pattern: "gemini-4-neon", displayName: "Gemini 4 Neon"),
    .init(pattern: "gemini-4-carbon", displayName: "Gemini 4 Carbon"),
    .init(pattern: "gemini-4-argon", displayName: "Gemini 4 Argon"),
    .init(pattern: "gemini-4-hydrogen", displayName: "Gemini 4 Hydrogen"),
    .init(pattern: "gemini-3.8-flash", displayName: "Gemini 3.8 Flash"),
    .init(pattern: "claude-opus-5-5", displayName: "Claude Opus 5.5"),
    .init(pattern: "claude-sonnet-5-5", displayName: "Claude Sonnet 5.5"),
    .init(pattern: "gpt-oss-120b", displayName: "GPT-OSS 120B"),
]

private func sourceModelDisplayName(for pattern: String) -> String {
    sourceModels.first(where: { $0.pattern == pattern })?.displayName ?? pattern
}

struct RoutingRuleRow: View {
    @Binding var rule: ModelRoutingConfig.RoutingRule
    let allProviders: [ModelRoutingConfig.ProviderConfig]
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("源模型", selection: Binding(
                get: { rule.sourceModelPattern },
                set: { newValue in
                    rule.sourceModelPattern = newValue
                    rule.sourceDisplayName = sourceModelDisplayName(for: newValue)
                }
            )) {
                ForEach(sourceModels, id: \.pattern) { m in
                    Text(m.displayName).tag(m.pattern)
                }
            }
            .labelsHidden()
            .frame(width: 140)

            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .font(.caption)
                .frame(width: 20)

            Picker("厂家", selection: Binding(
                get: {
                    if let pid = rule.targetProviderID,
                       let p = allProviders.first(where: { $0.id == pid }),
                       !p.enabled { return "" }
                    return rule.targetProviderID ?? ""
                },
                set: { newID in
                    let normalized = newID.isEmpty ? nil : newID
                    // 换服务商等于换了后端模型：旧的窗口/输出一律作废（内置 Gemini 同样适用，
                    // 它本来就不启用自定义窗口）。
                    if normalized != rule.targetProviderID {
                        rule.options = nil
                    }
                    rule.targetProviderID = normalized
                    if newID == LLMRouterProviderID {
                        rule.targetModel = nil
                    } else if let provider = allProviders.first(where: { $0.id == newID && $0.enabled }),
                       !provider.models.isEmpty {
                        rule.targetModel = provider.models[0]
                    } else {
                        rule.targetModel = nil
                    }
                }
            )) {
                Text("选择厂家").tag("")
                ForEach(allProviders.filter(\.enabled)) { p in
                    Text(p.name).tag(p.id)
                }
                Divider()
                Text("LLM Router").tag(LLMRouterProviderID)
            }
            .labelsHidden()
            .frame(width: 130)

            if rule.targetProviderID == LLMRouterProviderID {
                Text("关键词路由")
                    .font(.caption)
                    .foregroundStyle(.purple)
                    .frame(width: 170)
            } else if let pid = rule.targetProviderID,
               let provider = allProviders.first(where: { $0.id == pid && $0.enabled }) {
                Picker("模型", selection: Binding(
                    get: { rule.targetModel ?? "" },
                    // 换了目标模型就把窗口/输出重置：沿用上一条模型的窗口是"看起来配了、
                    // 实际错配"的最坏状态，宁可让用户按新模型重填。
                    set: { newValue in
                        let normalized = newValue.isEmpty ? nil : newValue
                        if normalized != rule.targetModel {
                            rule.options = nil
                        }
                        rule.targetModel = normalized
                    }
                )) {
                    Text("选择模型").tag("")
                    ForEach(provider.models, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            } else {
                Spacer().frame(width: 170)
            }

            // 上下文窗口对齐：写进规则 options，由 Go 代理改写模型目录里的
            // maxTokens / maxOutputTokens，让客户端认知的窗口等于实际上游模型的窗口。
            TextField("如 128000", text: contextWindowBinding)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 96)
                .disabled(rule.targetProviderID == nil || rule.targetProviderID == GeminiBuiltinProviderID)
                .help(rule.targetProviderID == GeminiBuiltinProviderID
                      ? "内置 Gemini 模型不启用自定义窗口（保持官方窗口）"
                      : "目标模型的真实上下文窗口（token）。留空 = 沿用内置窗口，压缩可能永远不触发；LLM Router 规则请按可能命中的最小窗口填")

            TextField("如 8192", text: maxOutputTokensBinding)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 84)
                .disabled(rule.targetProviderID == nil || rule.targetProviderID == GeminiBuiltinProviderID)
                .help(rule.targetProviderID == GeminiBuiltinProviderID
                      ? "内置 Gemini 模型不启用自定义窗口（保持官方值）"
                      : "目标模型的单次最大输出 token。留空 = 沿用内置值")

            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
            }
            .iconButtonStyle()
            .help("删除此规则")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
    }

    // MARK: - 窗口对齐（RoutingRule.options）

    /// `context_window` / `max_output_tokens` 只收数字；清空即从 options 里移除，
    /// 两个都空时把 options 置回 nil，保持 JSON 干净。
    private var contextWindowBinding: Binding<String> {
        optionBinding(key: OptionKey.contextWindow)
    }

    private var maxOutputTokensBinding: Binding<String> {
        optionBinding(key: OptionKey.maxOutputTokens)
    }

    private enum OptionKey {
        static let contextWindow = "context_window"
        static let maxOutputTokens = "max_output_tokens"
    }

    private func optionBinding(key: String) -> Binding<String> {
        Binding(
            get: { rule.options?[key] ?? "" },
            set: { newValue in
                var options = rule.options ?? [:]
                let digits = newValue.filter(\.isNumber)
                if digits.isEmpty {
                    options.removeValue(forKey: key)
                } else {
                    options[key] = digits
                }
                rule.options = options.isEmpty ? nil : options
            }
        )
    }
}

// MARK: - LLMRouter Rule Row

struct LLMRouterRuleRow: View {
    @Binding var rule: ModelRoutingConfig.LLMRouterRule
    let allProviders: [ModelRoutingConfig.ProviderConfig]
    @State private var keywordsText: String = ""
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // Keywords input
            TextField("前端,React,Vue", text: $keywordsText)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 200)
                .onChange(of: keywordsText) { newValue in
                    rule.keywords = newValue
                        .components(separatedBy: CharacterSet(charactersIn: ",，、;| \t\n"))
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                }

            // Match mode
            Picker("匹配模式", selection: $rule.matchMode) {
                Text("任一").tag("any")
                Text("全部").tag("all")
            }
            .labelsHidden()
            .frame(width: 90)

            // Target provider
            Picker("厂家", selection: $rule.targetProviderID) {
                Text("选择").tag("")
                ForEach(allProviders.filter(\.enabled)) { p in
                    Text(p.name).tag(p.id)
                }
                Divider()
                Text("Gemini（内置）").tag(GeminiBuiltinProviderID)
            }
            .labelsHidden()
            .frame(width: 120)

            // Target model
            if rule.targetProviderID == GeminiBuiltinProviderID {
                Picker("模型", selection: $rule.targetModel) {
                    Text("选择").tag("")
                    ForEach(GeminiBuiltinModels) { m in
                        Text(m.displayName).tag(m.id)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
            } else if let provider = allProviders.first(where: { $0.id == rule.targetProviderID && $0.enabled }) {
                Picker("模型", selection: $rule.targetModel) {
                    Text("选择").tag("")
                    ForEach(provider.models, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 160)
            } else {
                Spacer().frame(width: 160)
            }

            Button(action: onDelete) {
                Image(systemName: "xmark.circle.fill")
            }
            .iconButtonStyle()
            .help("删除此规则")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .onAppear {
            keywordsText = rule.keywords.joined(separator: ",")
        }
    }
}

// MARK: - Preview

#if false
#Preview {
    ModelRoutingView()
        .environmentObject(LauncherAppState())
}
#endif
