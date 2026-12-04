import SwiftUI

struct ActivationView: View {
    @EnvironmentObject private var appState: LauncherAppState
    @State private var code: String = ""
    @State private var errorMessage: String? = nil
    @State private var isLoading: Bool = false

    var body: some View {
        VStack(spacing: 22) {
            header

            codeInput

            Text("激活后本机无需再次输入")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 32)
        .frame(width: 420)
        .background(LauncherTheme.canvasBackground)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.16), Color.accentColor.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 1)

                if let url = Bundle.main.url(forResource: "qrcode", withExtension: "jpg"),
                   let nsImage = NSImage(contentsOf: url) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 108, height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(8)
                } else {
                    Image(systemName: "key.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(width: 126, height: 126)
            .shadow(color: .black.opacity(0.10), radius: 10, y: 3)

            VStack(spacing: 5) {
                Text("激活 Antigravity Proxy Launcher")
                    .font(.system(size: 15, weight: .semibold))

                HStack(spacing: 0) {
                    Text("请关注公众号，发送关键词")
                        .foregroundStyle(.secondary)
                    Text(" 激活码 ")
                        .foregroundStyle(Color.accentColor)
                        .fontWeight(.semibold)
                    Text("获取激活码")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
            }
        }
    }

    // MARK: - Input

    private var codeInput: some View {
        VStack(spacing: 12) {
            TextField("例如：AG-XXXX-XXXX", text: $code)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LauncherTheme.insetBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(errorMessage == nil
                                      ? LauncherTheme.subtleBorder
                                      : Color.red.opacity(0.45),
                                      lineWidth: 1)
                )
                .onSubmit { activate() }

            if let errorMessage {
                InlineBannerView(style: .danger, message: errorMessage)
                    .transition(.opacity)
            }

            Button(action: activate) {
                HStack(spacing: 6) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 12, height: 12)
                    }
                    Text(isLoading ? "验证中…" : "激活")
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(ModernActionButtonStyle(variant: .primary))
            .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
        }
        .animation(.easeInOut(duration: 0.2), value: errorMessage)
    }

    private func activate() {
        guard !code.isEmpty else { return }
        isLoading = true
        errorMessage = nil

        // 模拟一点网络延迟体验
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let result = appState.verifyActivation(code: code)
            isLoading = false
            if !result.success {
                errorMessage = result.message
            }
        }
    }
}
