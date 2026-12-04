import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: LauncherAppState
    @EnvironmentObject private var authViewModel: AuthViewModel
    @State private var revealGoogleClientSecret = false
    @State private var revealGithubToken = false
    @State private var isTestingCredentials = false
    @State private var credentialTestResult: String?
    /// 手动重启网关的进行状态与结果。以前点完只写日志，界面上毫无反馈。
    @State private var isRestartingGateway = false
    @State private var gatewayRestartFeedback: String?
    @State private var gatewayRestartFailed = false
    private let proxyManager = ProxyManager.shared

    /// 缓存的网关状态。不能直接用 ProxyManager.gatewayState：它内部同步 spawn
    /// launchctl，放在 body 里会让每次重绘都跑好几个子进程。
    @State private var gatewayState: ProxyManager.GatewayState = .stopped

    private func refreshGatewayState() {
        proxyManager.gatewayStateAsync { gatewayState = $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LauncherTheme.sectionSpacing) {
                LauncherPageHeader(
                    icon: "gearshape.fill",
                    iconColor: .gray,
                    title: "偏好设置",
                    subtitle: "控制底层修复流程行为、自恢复策略与调度参数。"
                )

                appearanceCard
                gatewayCard
                oauthCard
                updateCard
                footerCard

                Spacer(minLength: 0)
            }
            .padding(LauncherTheme.pagePadding)
        }
        .background(LauncherTheme.canvasBackground)
        .onAppear {
            appState.loadSettings()
            refreshGatewayState()
        }
        .animation(.easeInOut(duration: 0.25), value: credentialTestResult)
    }

    private var rowDivider: some View {
        Divider().opacity(0.4)
    }

    // MARK: - 外观

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionCardHeader(
                icon: "dock.rectangle",
                iconColor: .teal,
                title: "外观",
                subtitle: "窗口与 Dock 呈现方式"
            )

            VStack(spacing: 0) {
                FormRow(
                    title: "隐藏 Dock 图标",
                    subtitle: "隐藏后需重启应用生效，应用仅显示在菜单栏中。"
                ) {
                    Toggle("", isOn: $appState.settingsDraft.hideDockIcon)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
            }
            .padding(.horizontal, 12)
            .background(innerSurface)
        }
        .cardStyle()
    }

    // MARK: - 本地网关

    private var gatewayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionCardHeader(
                icon: "network.badge.shield.half.filled",
                iconColor: .indigo,
                title: "本地网关 (18081)",
                subtitle: "Antigravity / IDE 中由 Go 写成的组件都经由此网关代理"
            ) {
                StatusDotBadge(
                    text: gatewayState.isRunning ? "运行中" : "未运行",
                    color: gatewayState.isRunning ? .green : .secondary,
                    pulsing: gatewayState.isRunning
                )
            }

            VStack(spacing: 0) {
                FormRow(title: "当前托管方式", subtitle: gatewayState.label) {
                    Button {
                        restartGateway()
                    } label: {
                        if isRestartingGateway {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.55).frame(width: 12, height: 12)
                                Text("重启中…")
                            }
                        } else {
                            ButtonLabel(icon: "arrow.triangle.2.circlepath", text: "重启网关")
                        }
                    }
                    .buttonStyle(ModernActionButtonStyle(variant: .secondary, compact: true))
                    .disabled(isRestartingGateway)
                }

                rowDivider

                FormRow(
                    title: "退出后保留网关",
                    subtitle: appState.settingsDraft.keepGatewayAlive
                        ? "网关交给 launchd 常驻，退出 Launcher / 崩溃 / 重启都不影响，可继续给本机其它工具提供 127.0.0.1:18081 的模型服务。"
                        : "网关随 Launcher 一起停止，不占用后台；LaunchAgent 配置保留，下次打开 Launcher 会自动拉起。"
                ) {
                    Toggle("", isOn: $appState.settingsDraft.keepGatewayAlive)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
            }
            .padding(.horizontal, 12)
            .background(innerSurface)

            if let feedback = gatewayRestartFeedback {
                InlineBannerView(
                    style: gatewayRestartFailed ? .danger : .success,
                    message: feedback
                )
                .transition(.opacity)
            }

            Text("网关是应用的组成部分，随 Launcher 安装与启动；这里只提供手动重启（改了上游代理等设置后想立即生效时可点）。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    appState.loadSettings()
                } label: {
                    ButtonLabel(icon: "arrow.counterclockwise", text: "恢复默认")
                }
                .secondaryActionStyle()

                Button {
                    appState.saveSettings()
                    // RunAtLoad / KeepAlive 只在 bootstrap 时读取，改完要重载网关
                    ProxyManager.shared.applyGatewayPolicy()
                } label: {
                    ButtonLabel(icon: "square.and.arrow.down", text: "保存并应用")
                }
                .primaryActionStyle()

                Spacer()
            }
        }
        .cardStyle()
        .animation(.easeInOut(duration: 0.2), value: gatewayRestartFeedback)
    }

    // MARK: - OAuth

    private var oauthCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionCardHeader(
                icon: "person.badge.key",
                iconColor: .mint,
                title: "Google OAuth 登录",
                subtitle: "配额看板与账号态依赖这组 OAuth 凭据"
            ) {
                authStatusBadge
            }

            VStack(spacing: 0) {
                FormRow(title: "Client ID", subtitle: nil) {
                    TextField("填写 Google OAuth Client ID", text: $appState.settingsDraft.googleOAuthClientID)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 300)
                }

                rowDivider

                FormRow(title: "Client Secret", subtitle: nil) {
                    HStack(spacing: 6) {
                        Group {
                            if revealGoogleClientSecret {
                                TextField("填写 Google OAuth Client Secret", text: $appState.settingsDraft.googleOAuthClientSecret)
                            } else {
                                SecureField("填写 Google OAuth Client Secret", text: $appState.settingsDraft.googleOAuthClientSecret)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing)

                        Button {
                            revealGoogleClientSecret.toggle()
                        } label: {
                            ButtonLabel(
                                icon: revealGoogleClientSecret ? "eye.slash" : "eye",
                                text: revealGoogleClientSecret ? "隐藏" : "显示"
                            )
                        }
                        .buttonStyle(ModernActionButtonStyle(variant: .secondary, compact: true))
                    }
                    .frame(width: 300)
                }
            }
            .padding(.horizontal, 12)
            .background(innerSurface)

            HStack(spacing: 10) {
                Button(action: testOAuthCredentials) {
                    ButtonLabel(
                        icon: isTestingCredentials ? "hourglass" : "checkmark.shield",
                        text: isTestingCredentials ? "验证中..." : "测试凭据有效性"
                    )
                }
                .secondaryActionStyle()
                .disabled(isTestingCredentials)

                if let result = credentialTestResult {
                    Text(result)
                        .font(.system(size: 11))
                        .foregroundStyle(result.hasPrefix("✓") ? .green : .red)
                        .transition(.opacity)
                }

                Spacer()
            }

            Text("说明：若同时设置了环境变量 AG_GOOGLE_CLIENT_ID / AG_GOOGLE_CLIENT_SECRET，环境变量优先。点击「保存并应用」后凭据即生效。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    // MARK: - 更新

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionCardHeader(
                icon: "arrow.down.circle",
                iconColor: .purple,
                title: "Launcher 更新提醒",
                subtitle: "当前版本 \(appState.launcherVersionText)"
            ) {
                if let info = appState.releaseUpdateInfo,
                   info.isUpdateAvailable,
                   !appState.isReleaseVersionIgnored(info.latestVersion) {
                    StatusDotBadge(text: "有新版 \(info.latestVersion)", color: .orange)
                }
            }

            VStack(spacing: 0) {
                FormRow(title: "更新来源", subtitle: nil) {
                    TextField("GitHub 仓库地址，如 OpsinTech/AntigravityProxyLauncher", text: $appState.settingsDraft.releaseFeedURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 340)
                }

                rowDivider

                FormRow(title: "授信域名", subtitle: "仅自建 feed 时需要，逗号分隔") {
                    TextField("可选", text: $appState.settingsDraft.releaseFeedTrustedHosts)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 340)
                }

                rowDivider

                FormRow(title: "GitHub Token", subtitle: "配置后 API 限额从 60 次/小时提升至 5000 次/小时") {
                    HStack(spacing: 6) {
                        Group {
                            if revealGithubToken {
                                TextField("可选", text: $appState.settingsDraft.githubToken)
                            } else {
                                SecureField("可选", text: $appState.settingsDraft.githubToken)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .multilineTextAlignment(.trailing)

                        Button {
                            revealGithubToken.toggle()
                        } label: {
                            ButtonLabel(
                                icon: revealGithubToken ? "eye.slash" : "eye",
                                text: revealGithubToken ? "隐藏" : "显示"
                            )
                        }
                        .buttonStyle(ModernActionButtonStyle(variant: .secondary, compact: true))
                    }
                    .frame(width: 340)
                }
            }
            .padding(.horizontal, 12)
            .background(innerSurface)

            HStack(spacing: 10) {
                Button {
                    appState.checkLauncherUpdates(manual: true)
                } label: {
                    ButtonLabel(icon: "arrow.down.circle", text: "检查更新")
                }
                .primaryActionStyle()

                Button {
                    appState.checkLauncherUpdates(manual: true, forceRefresh: true)
                } label: {
                    ButtonLabel(icon: "arrow.clockwise", text: "强制刷新")
                }
                .secondaryActionStyle()
                .help("清除缓存并重新检查")

                if !appState.settingsDraft.releaseIgnoredVersion.isEmpty {
                    Text("已忽略版本: \(appState.settingsDraft.releaseIgnoredVersion)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    Button {
                        appState.clearIgnoredReleaseVersion()
                    } label: {
                        ButtonLabel(icon: "bell", text: "恢复提醒")
                    }
                    .secondaryActionStyle()
                }

                Spacer()
            }

            if let status = appState.releaseUpdateStatusMessage, !status.isEmpty {
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let error = appState.releaseUpdateErrorMessage, !error.isEmpty {
                InlineBannerView(style: .danger, message: error)
            }

            Text("Token 仅用于检查更新，权限范围只需 public_repo（或无权限亦可）。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    // MARK: - Footer

    private var footerCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("运行时用户层环境变量路径: \(FileSystemPaths.settingsFile.path)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer(minLength: 8)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(FileSystemPaths.settingsFile.path, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .iconButtonStyle()
            .help("复制路径")
        }
        .cardStyle(padding: 12)
    }

    // MARK: - Helpers

    private var innerSurface: some View {
        RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
            .fill(LauncherTheme.insetBackground)
            .overlay(
                RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
                    .strokeBorder(LauncherTheme.subtleBorder, lineWidth: 1)
            )
    }

    /// 手动重启网关，并把结果同时显示在行内和全局提示里。
    private func restartGateway() {
        guard !isRestartingGateway else { return }
        isRestartingGateway = true
        gatewayRestartFeedback = nil
        gatewayRestartFailed = false
        appState.showToast("正在重启本地网关…", kind: .info, duration: 3)

        proxyManager.restartGatewayManually { outcome in
            isRestartingGateway = false
            switch outcome {
            case .healthy:
                gatewayRestartFeedback = "网关已重启，18081 端口健康检查通过"
                gatewayRestartFailed = false
                appState.showToast("网关已重启，健康检查通过", kind: .success)
            case .unhealthy:
                gatewayRestartFeedback = "网关未在预期时间内监听 18081，请查看诊断页日志"
                gatewayRestartFailed = true
                appState.showToast("网关重启失败：18081 无响应", kind: .failure)
            case .alreadyStarting:
                gatewayRestartFeedback = "网关正在启动中，请稍后再试"
                gatewayRestartFailed = true
                appState.showToast("网关正在启动中，请稍后再试", kind: .info)
            }
            // 结果出来后再刷新一次状态点，避免显示旧值。
            refreshGatewayState()
        }
    }

    // MARK: - OAuth 凭据验证

    /// 通过尝试启动 OAuth 流程的第一步（构建授权 URL）来验证凭据是否有效。
    /// 这不会真正打开浏览器，只会校验 client_id 是否合法。
    private func testOAuthCredentials() {
        guard !isTestingCredentials else { return }

        let clientID = appState.settingsDraft.googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let clientSecret = appState.settingsDraft.googleOAuthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !clientID.isEmpty, !clientSecret.isEmpty else {
            credentialTestResult = "✗ 请先填写 Client ID 和 Client Secret"
            return
        }

        guard !clientID.hasPrefix("YOUR_"), !clientSecret.hasPrefix("YOUR_") else {
            credentialTestResult = "✗ 请替换为真实的 Google OAuth 凭据"
            return
        }

        isTestingCredentials = true
        credentialTestResult = nil

        Task {
            do {
                // 通过构建一个最小化的授权 URL 来校验 client_id 格式
                var components = URLComponents(url: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!, resolvingAgainstBaseURL: false)
                components?.queryItems = [
                    URLQueryItem(name: "client_id", value: clientID),
                    URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:0/callback"),
                    URLQueryItem(name: "response_type", value: "code"),
                    URLQueryItem(name: "scope", value: "openid email"),
                    URLQueryItem(name: "state", value: "test"),
                    URLQueryItem(name: "code_challenge", value: "test"),
                    URLQueryItem(name: "code_challenge_method", value: "S256")
                ]

                guard let url = components?.url else {
                    throw NSError(domain: "Settings", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法构建授权 URL"])
                }

                // 尝试访问 Google OAuth 端点，验证 client_id 是否被 Google 识别
                var request = URLRequest(url: url, timeoutInterval: 10)
                request.httpMethod = "GET"

                let (_, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw NSError(domain: "Settings", code: 2, userInfo: [NSLocalizedDescriptionKey: "无效的响应"])
                }

                if http.statusCode == 200 {
                    await MainActor.run {
                        credentialTestResult = "✓ 凭据格式有效，Google 端点可达"
                        isTestingCredentials = false
                    }
                } else if http.statusCode == 400 {
                    await MainActor.run {
                        // 400 通常表示 redirect_uri 不匹配，但 client_id 被识别了
                        credentialTestResult = "✓ Client ID 被 Google 识别（redirect_uri 将在实际登录时动态指定）"
                        isTestingCredentials = false
                    }
                } else {
                    await MainActor.run {
                        credentialTestResult = "✗ 服务器返回异常状态码 \(http.statusCode)"
                        isTestingCredentials = false
                    }
                }
            } catch {
                await MainActor.run {
                    credentialTestResult = "✗ 网络错误: \(error.localizedDescription)"
                    isTestingCredentials = false
                }
            }
        }
    }

    // MARK: - 认证状态徽章

    private var authStatusBadge: some View {
        StatusDotBadge(
            text: authViewModel.accounts.isEmpty
                ? "未登录"
                : "已登录 \(authViewModel.accounts.count) 个账户",
            color: authViewModel.accounts.isEmpty ? .secondary : .green
        )
        .help(authViewModel.activeAccount.map { "活跃账户：\($0.email)" } ?? "")
    }
}
