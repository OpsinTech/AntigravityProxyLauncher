import Foundation

struct CommandResult {
    let status: Int32
    let stdout: String
    let stderr: String
}

enum CommandRunnerError: Error {
    case executableNotFound(String)
    case nonZeroExit(CommandResult)
    case commandFailed(tool: String, message: String)
    case timedOut(tool: String, seconds: TimeInterval)
}

extension CommandRunnerError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "可执行文件不存在: \(path)"
        case .nonZeroExit(let result):
            let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if stderr.isEmpty {
                return "命令执行失败，退出码: \(result.status)"
            }
            return "命令执行失败，退出码: \(result.status)，stderr: \(stderr)"
        case .commandFailed(let tool, let message):
            return "\(tool) 不可用: \(message)"
        case .timedOut(let tool, let seconds):
            return "\(tool) 执行超时（\(Int(seconds))s），已强制终止"
        }
    }
}

/// 外部命令执行的**唯一**入口。
///
/// 这里集中解决一类曾经反复咬人的问题：用 `Process` + `Pipe` 抓输出时，如果先
/// `waitUntilExit()` 再 `readDataToEndOfFile()`，一旦子进程输出超过管道缓冲
/// （macOS 约 64KB）就会**父子互锁、永不返回**。
///
/// 真实事故：`security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain`
/// 的输出约 400KB，这个顺序让「系统根证书」这条路 100% 卡死，程序静默回退到
/// login keychain，把「用户自己的几张证书 + goproxy CA」写进 combined_ca.pem，
/// 用户侧表现为 `Post "https://oauth2.googleapis.com/token": x509: certificate
/// signed by unknown authority`。而 login keychain 输出只有几 KB、从不触发缓冲上限，
/// 于是这条 bug 表现成「总是判死正确的来源、放行错误的来源」，极难从现象反推。
///
/// 因此本类型给三个硬保证：
///  1. stdout / stderr 由两个后台线程**并发排空**，任何输出规模都不死锁；
///  2. 超过 `timeout` 先 SIGTERM、再 SIGKILL，**永不无限等待**；
///  3. 返回的是完整输出（读者拿到 EOF 与子进程退出是同一时刻）。
///
/// 新增外部命令调用请一律走这里，不要再手写 `Process` + `Pipe`。
struct CommandRunner {

    /// 运行命令并捕获输出；非零退出**不抛错**，由调用方判断 `result.status`。
    ///
    /// - Throws: 启动失败（`commandFailed`）或超时（`timedOut`）。
    @discardableResult
    static func capture(
        _ executable: String,
        _ arguments: [String] = [],
        timeout: TimeInterval = 30,
        environment: [String: String]? = nil
    ) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw CommandRunnerError.commandFailed(tool: executable, message: error.localizedDescription)
        }

        let outBox = PipeBox()
        let errBox = PipeBox()
        let readers = DispatchGroup()

        func drain(_ pipe: Pipe, into box: PipeBox) {
            readers.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                // 阻塞到 EOF —— 也就是子进程关闭写端（退出）为止。
                // 与下面等待进程退出**并行**发生，所以不会互锁。
                box.store(pipe.fileHandleForReading.readDataToEndOfFile())
                readers.leave()
            }
        }
        drain(outPipe, into: outBox)
        drain(errPipe, into: errBox)

        var timedOut = false
        if readers.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()                                  // SIGTERM
            if readers.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)         // 兜底
                _ = readers.wait(timeout: .now() + 2)
            }
        }
        // 此时管道已到 EOF，这一步立即返回。
        process.waitUntilExit()

        let result = CommandResult(
            status: process.terminationStatus,
            stdout: String(decoding: outBox.data, as: UTF8.self),
            stderr: String(decoding: errBox.data, as: UTF8.self)
        )

        if timedOut {
            throw CommandRunnerError.timedOut(tool: executable, seconds: timeout)
        }
        return result
    }

    /// 运行命令；非零退出抛 `nonZeroExit`。
    @discardableResult
    static func run(_ executable: String, _ arguments: [String] = [], timeout: TimeInterval = 30) throws -> CommandResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw CommandRunnerError.executableNotFound(executable)
        }
        let result = try capture(executable, arguments, timeout: timeout)
        if result.status != 0 {
            throw CommandRunnerError.nonZeroExit(result)
        }
        return result
    }

    /// 可执行文件缺失 / 启动失败 / 超时都返回 nil（非零退出照常返回结果）。
    ///
    /// 用于「只为探测状态」的调用点（launchctl print、lsof、security …），
    /// 它们不关心失败原因，只需要一个结果或没有结果。
    static func captureIfAvailable(
        _ executable: String,
        _ arguments: [String] = [],
        timeout: TimeInterval = 30
    ) -> CommandResult? {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        return try? capture(executable, arguments, timeout: timeout)
    }
}

/// 跨线程收集管道数据的小容器（reader 在后台队列写，调用方在等待结束后读）。
private final class PipeBox {
    private let lock = NSLock()
    private var storage = Data()

    func store(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
