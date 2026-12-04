import SwiftUI
import AppKit

// MARK: - Design Tokens & Surface Hierarchy

enum LauncherTheme {
    /// Page canvas background — gives cards subtle elevation in both Light and Dark modes.
    static var canvasBackground: Color {
        Color(nsColor: .windowBackgroundColor)
    }

    /// Primary elevated card surface.
    static var cardBackground: Color {
        Color(nsColor: .controlBackgroundColor)
    }

    /// Recessed / inner container surface.
    static var insetBackground: Color {
        Color.primary.opacity(0.035)
    }

    /// Crisp 1pt hairline border that remains visible in both Light and Dark modes.
    static var cardBorder: Color {
        Color.primary.opacity(0.085)
    }

    /// Subtle divider / inner border.
    static var subtleBorder: Color {
        Color.primary.opacity(0.06)
    }

    static let cardCornerRadius: CGFloat = 12
    static let innerCornerRadius: CGFloat = 9
    static let pagePadding: CGFloat = 24
    static let sectionSpacing: CGFloat = 18
}

// MARK: - Interactive Button Styles

struct ModernActionButtonStyle: ButtonStyle {
    enum Variant {
        case primary
        case success
        case secondary
        case danger
    }

    let variant: Variant
    var compact: Bool = false

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: fontWeight))
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5 : 6)
            .foregroundStyle(foregroundColor)
            .background(backgroundView(isPressed: configuration.isPressed))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
            .shadow(
                color: shadowColor(isPressed: configuration.isPressed),
                radius: configuration.isPressed ? 1 : 3,
                x: 0,
                y: configuration.isPressed ? 0 : 1
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.975 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private var fontWeight: Font.Weight {
        switch variant {
        case .primary, .success: return .semibold
        case .secondary, .danger: return .medium
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary, .success:
            return .white
        case .secondary:
            return .primary.opacity(0.88)
        case .danger:
            return Color(nsColor: .systemRed)
        }
    }

    @ViewBuilder
    private func backgroundView(isPressed: Bool) -> some View {
        switch variant {
        case .primary:
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(isPressed ? 0.85 : (isHovered ? 0.94 : 1.0)),
                    Color.accentColor.opacity(isPressed ? 0.78 : (isHovered ? 0.86 : 0.92))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .success:
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.72, blue: 0.42).opacity(isPressed ? 0.85 : (isHovered ? 0.95 : 1.0)),
                    Color(red: 0.12, green: 0.62, blue: 0.35).opacity(isPressed ? 0.80 : (isHovered ? 0.90 : 0.96))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .secondary:
            Color.primary.opacity(isPressed ? 0.11 : (isHovered ? 0.075 : 0.045))
        case .danger:
            Color.red.opacity(isPressed ? 0.18 : (isHovered ? 0.13 : 0.08))
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary, .success:
            return Color.white.opacity(0.18)
        case .secondary:
            return Color.primary.opacity(isHovered ? 0.16 : 0.10)
        case .danger:
            return Color.red.opacity(isHovered ? 0.32 : 0.20)
        }
    }

    private func shadowColor(isPressed: Bool) -> Color {
        guard isEnabled, !isPressed else { return .clear }
        switch variant {
        case .primary:
            return Color.accentColor.opacity(0.22)
        case .success:
            return Color.green.opacity(0.20)
        case .secondary, .danger:
            return Color.black.opacity(0.03)
        }
    }
}

struct ModernIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(configuration.isPressed
                          ? Color.primary.opacity(0.12)
                          : (isHovered ? Color.primary.opacity(0.07) : Color.clear))
            )
            .opacity(isEnabled ? 1.0 : 0.4)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

// MARK: - Standard Button & Surface Modifiers

extension View {
    func primaryActionStyle() -> some View {
        self.buttonStyle(ModernActionButtonStyle(variant: .primary))
    }

    func secondaryActionStyle() -> some View {
        self.buttonStyle(ModernActionButtonStyle(variant: .secondary))
    }

    func dangerActionStyle() -> some View {
        self.buttonStyle(ModernActionButtonStyle(variant: .danger))
    }

    func successActionStyle() -> some View {
        self.buttonStyle(ModernActionButtonStyle(variant: .success))
    }

    func iconButtonStyle() -> some View {
        self.buttonStyle(ModernIconButtonStyle())
    }

    /// Unified elevated card container across all views.
    func cardStyle(accent: Color? = nil, padding: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                    .fill(LauncherTheme.cardBackground)
                    .shadow(color: .black.opacity(0.045), radius: 8, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LauncherTheme.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        accent != nil ? accent!.opacity(0.32) : LauncherTheme.cardBorder,
                        lineWidth: 1
                    )
            )
    }

    /// Subtle recessed inner container (for grouped rows, tables, code paths).
    func innerPanelStyle(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
                    .fill(LauncherTheme.insetBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: LauncherTheme.innerCornerRadius, style: .continuous)
                    .strokeBorder(LauncherTheme.subtleBorder, lineWidth: 1)
            )
    }
}

/// 带图标的按钮标签
struct ButtonLabel: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
        }
    }
}

// MARK: - Shared Page & Section Headers

/// 统一的页面顶部标题栏组件
struct LauncherPageHeader<Trailing: View>: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing

    init(
        icon: String,
        iconColor: Color = .accentColor,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [iconColor.opacity(0.18), iconColor.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(iconColor.opacity(0.24), lineWidth: 1)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            trailing()
        }
    }
}

/// 卡片内部统一的分区标题行
struct SectionCardHeader<Trailing: View>: View {
    let icon: String
    let iconColor: Color
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(
        icon: String,
        iconColor: Color = .accentColor,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(iconColor.opacity(0.13))
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            trailing()
        }
    }
}

// MARK: - Status Pill & Inline Banner

/// 带状态的胶囊徽章（文字 + 呼吸圆点）
struct StatusDotBadge: View {
    let text: String
    let color: Color
    var pulsing: Bool = false

    @State private var pulse = false

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if pulsing {
                    Circle()
                        .fill(color.opacity(0.35))
                        .frame(width: 12, height: 12)
                        .scaleEffect(pulse ? 1.25 : 0.75)
                        .opacity(pulse ? 0.0 : 0.8)
                }
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
            }
            .frame(width: 10, height: 10)

            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(color == .secondary ? Color.secondary : color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(color.opacity(0.11))
        )
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.22), lineWidth: 1)
        )
        .onAppear {
            guard pulsing else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// 统一的页内提示横幅（警告 / 错误 / 引导）
struct InlineBannerView<Actions: View>: View {
    enum Style {
        case info
        case warning
        case danger
        case success

        var color: Color {
            switch self {
            case .info: return .blue
            case .warning: return .orange
            case .danger: return .red
            case .success: return .green
            }
        }

        var icon: String {
            switch self {
            case .info: return "info.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .danger: return "xmark.octagon.fill"
            case .success: return "checkmark.circle.fill"
            }
        }
    }

    let style: Style
    let message: String
    @ViewBuilder var actions: () -> Actions

    init(
        style: Style,
        message: String,
        @ViewBuilder actions: @escaping () -> Actions
    ) {
        self.style = style
        self.message = message
        self.actions = actions
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: style.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(style.color)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            actions()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(style.color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style.color.opacity(0.24), lineWidth: 1)
        )
    }
}

extension InlineBannerView where Actions == EmptyView {
    init(style: Style, message: String) {
        self.init(style: style, message: message, actions: { EmptyView() })
    }
}

// MARK: - Global Toast

/// 窗口底部的全局提示条。
///
/// 挂在根视图上，所以任何页面触发的动作（重启网关、保存并应用路由）都能让用户
/// 立刻看到结果，而不是只有日志里才有痕迹。
struct LauncherToastOverlay: View {
    @EnvironmentObject private var appState: LauncherAppState

    var body: some View {
        VStack {
            Spacer()
            if let toast = appState.toast {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(tint(for: toast.kind).opacity(0.16))
                            .frame(width: 22, height: 22)
                        Image(systemName: symbolName(for: toast.kind))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tint(for: toast.kind))
                    }

                    Text(toast.message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(action: { appState.dismissToast() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("关闭提示")
                }
                .padding(.leading, 10)
                .padding(.trailing, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.16), radius: 14, y: 5)
                .padding(.bottom, 24)
                .padding(.horizontal, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: appState.toast?.id)
        .allowsHitTesting(appState.toast != nil)
    }

    private func symbolName(for kind: LauncherToast.Kind) -> String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .failure: return "exclamationmark.triangle.fill"
        }
    }

    private func tint(for kind: LauncherToast.Kind) -> Color {
        switch kind {
        case .success: return .green
        case .info: return .blue
        case .failure: return .orange
        }
    }
}
