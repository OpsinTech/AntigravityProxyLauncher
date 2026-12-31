import Foundation

enum TargetType {
    case appBundle
    case cliBinary
}

enum TargetApp: String, Codable, CaseIterable, Identifiable {
    case antigravity
    case antigravityIDE
    case gemini
    case agy
    case codex

    var id: String { self.rawValue }

    var targetType: TargetType {
        switch self {
        case .antigravity, .antigravityIDE, .gemini: return .appBundle
        case .agy, .codex: return .cliBinary
        }
    }

    var ideType: String {
        switch self {
        case .antigravity: return "ANTIGRAVITY"
        case .antigravityIDE: return "ANTIGRAVITY_IDE"
        case .gemini: return "GEMINI"
        case .agy: return "CLI"
        case .codex: return "CODEX"
        }
    }

    /// Source type for model routing categorization.
    /// - "google": Google-ecosystem apps (Antigravity, Antigravity IDE, Agy)
    /// - nil: not yet supported (Codex)
    var sourceType: String? {
        switch self {
        case .codex: return nil
        case .antigravity, .antigravityIDE, .gemini, .agy: return "google"
        }
    }

    var iconName: String {
        switch self {
        case .antigravity: return "gauge.with.needle"
        case .antigravityIDE: return "macwindow.badge.plus"
        case .gemini: return "sparkles"
        case .agy: return "terminal.fill"
        case .codex: return "cube.fill"
        }
    }

    var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .antigravityIDE: return "Antigravity IDE"
        case .gemini: return "Gemini"
        case .agy: return "Agy CLI"
        case .codex: return "Codex"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .antigravity: return "com.google.antigravity"
        case .antigravityIDE: return "com.google.antigravity-ide"
        case .gemini: return "com.google.GeminiMacOS"
        case .agy, .codex: return ""
        }
    }

    var defaultPath: String {
        switch self {
        case .antigravity: return "/Applications/Antigravity.app"
        case .antigravityIDE: return "/Applications/Antigravity IDE.app"
        case .gemini: return "/Applications/Gemini.app"
        case .agy: return "~/.local/bin/agy"
        case .codex: return "~/.local/bin/codex"
        }
    }

    /// wrapper 的文件名（只有 CLI 会用到；App 目标不落盘）。
    var patchedName: String {
        executableName
    }

    var launchArguments: [String] {
        switch self {
        // Chromium/Electron flags. 原生 App（非 Electron）不能收这些参数：
        // `--use-mock-keychain` makes its OAuth layer use a volatile mock
        // keychain, so the stored Google account is never read and every launch
        // starts a brand-new sign-in (`signinStatus=noActiveAccount` →
        // `AuthCoordinator: No users configured, starting new OAuth flow`).
        // Only the Electron targets may receive these flags.
        case .antigravity, .antigravityIDE:
            return ["--use-mock-keychain", "--password-store=basic"]
        case .gemini, .agy, .codex:
            return []
        }
    }

    var environmentVariables: [String: String] {
        switch self {
        case .antigravity, .antigravityIDE:
            // HTTPS_PROXY/HTTP_PROXY 指向本地 MITM 网关（18081），不是一个可有可无的
            // 便利项：Antigravity 的 language_server 是 Go 程序（hardened runtime、
            // Google 签名，无法通过 DYLD 注入代理），它只认环境变量。缺了这两行，
            // language_server 会直连 172.217.x.x:443 并报
            // `dial tcp ...: i/o timeout`（loadCodeAssist / listExperiments 全失败）。
            return [
                "ELECTRON_NO_UPDATER": "1",
                "SUDisableAutomaticChecks": "YES",
                "HTTPS_PROXY": "http://127.0.0.1:18081",
                "HTTP_PROXY": "http://127.0.0.1:18081",
                "NO_PROXY": "127.0.0.1,localhost"
            ]
        case .gemini, .agy, .codex:
            // Gemini 原生 App 的 argo（libcurl / gRPC）不读 HTTPS_PROXY/HTTP_PROXY：
            // 它只在自己的 proxy resolver 启用后才走 macOS 系统代理（见
            // LaunchService.prepareGeminiArgoPreferences）。原生 Gemini 只用
            // Google 自己的模型，不参与模型路由，因此不注入指向 18081 的变量，
            // 也不依赖网关是否健康。
            return [:]
        }
    }

    /// The executable name inside Contents/MacOS/
    var executableName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .antigravityIDE: return "Electron"
        case .gemini: return "Gemini"
        case .agy: return "agy"
        case .codex: return "codex"
        }
    }

    /// Helper bundle IDs that need to be terminated when stopping the app
    var helperBundleIdentifiers: [String] {
        switch self {
        case .antigravity:
            return [
                "com.google.antigravity.helper",
                "com.google.antigravity.helper.GPU",
                "com.google.antigravity.helper.Plugin",
                "com.google.antigravity.helper.Renderer"
            ]
        case .antigravityIDE:
            return [
                "com.google.antigravity-ide.helper"
            ]
        case .gemini:
            return ["com.google.GeminiMacOS.launcher"]
        case .agy, .codex:
            return []
        }
    }

    // MARK: - App categorization

    /// All apps that are App Bundles (GUI apps)
    static var allAppBundles: [TargetApp] {
        allCases.filter { $0.targetType == .appBundle }
    }

    /// All apps that are CLI binaries
    static var allCLIApps: [TargetApp] {
        allCases.filter { $0.targetType == .cliBinary }
    }

    /// Apps that are currently supported (not coming soon)
    static var supportedApps: [TargetApp] {
        allCases.filter { $0.sourceType != nil }
    }

    // MARK: - CLI-specific properties

    /// Arguments to pass to the CLI binary to get its version string
    var cliVersionArgs: [String] {
        switch self {
        case .agy, .codex: return ["--version"]
        default: return []
        }
    }

    /// Extra environment variables exported by the CLI wrapper before exec'ing the real binary.
    ///
    /// `agy` ships a background auto-updater that rewrites files in its install
    /// directory. The downloaded build is notarized (hardened runtime, no
    /// `disable-library-validation`), so macOS silently ignores
    /// `DYLD_INSERT_LIBRARIES` for it and the tun injection disappears — the CLI
    /// then dials Google directly and login/API calls time out. The updater
    /// honours `AGY_CLI_DISABLE_AUTO_UPDATE`; CLI updates should instead go
    /// through the launcher's patch flow (which re-signs with our entitlements).
    var cliWrapperEnvironment: [String: String] {
        switch self {
        case .agy:
            return ["AGY_CLI_DISABLE_AUTO_UPDATE": "1"]
        case .antigravity, .antigravityIDE, .gemini, .codex:
            return [:]
        }
    }

    /// The real binary name inside the patched CLI directory
    var cliRealBinaryName: String {
        switch self {
        case .agy: return "agy-real"
        case .codex: return "codex-real"
        default: return ""
        }
    }

    /// Relative path from home to the patched CLI directory
    var cliPatchedDirRelativePath: String {
        switch self {
        case .agy: return ".antigravity/antigravity/bin"
        case .codex: return ".antigravity/codex/bin"
        default: return ""
        }
    }
}
