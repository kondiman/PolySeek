import Foundation
import AppKit
import Security

/// Starter og stopper slskd-motoren, der ligger inde i appen, og holder øje med forbindelsen.
@MainActor
final class Engine: ObservableObject {
    enum Status: Equatable {
        case stopped
        case starting
        case loggingIn
        case online
        case failed(String)

        var text: String {
            switch self {
            case .stopped: return "Ikke forbundet"
            case .starting: return "Starter motoren …"
            case .loggingIn: return "Logger ind på Soulseek …"
            case .online: return "Forbundet"
            case .failed(let why): return why
            }
        }
    }

    @Published private(set) var status: Status = .stopped
    private(set) var client: SlskdClient?

    static let httpPort = 5039          // kun på 127.0.0.1
    static let soulseekPort = 50300     // åbn denne TCP-port i routeren for de bedste forbindelser

    private var process: Process?
    private var stopping = false
    private let fm = FileManager.default

    private var appDir: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolySeek/slskd", isDirectory: true)
    }
    private var pidFile: URL { appDir.appendingPathComponent("slskd.pid") }

    /// Den slskd, der passer til Mac'ens processor.
    private var binary: URL? {
        #if arch(arm64)
        let folder = "slskd-arm64"
        #else
        let folder = "slskd-x64"
        #endif
        guard let res = Bundle.main.resourceURL else { return nil }
        let url = res.appendingPathComponent(folder).appendingPathComponent("slskd")
        return fm.isExecutableFile(atPath: url.path) ? url : nil
    }

    /// Fast, tilfældig nøgle, så kun PolySeek kan tale med motoren.
    private var apiKey: String {
        if let k = UserDefaults.standard.string(forKey: "engineKey"), k.count >= 32 { return k }
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let k = bytes.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(k, forKey: "engineKey")
        return k
    }

    func start(username: String, password: String) async {
        stop()
        stopping = false
        guard let bin = binary else {
            status = .failed("Motoren (slskd) mangler i appen – byg med build.sh")
            return
        }
        status = .starting
        do {
            try fm.createDirectory(at: appDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: appDir.appendingPathComponent("incomplete"), withIntermediateDirectories: true)
            killStale()
            let config = appDir.appendingPathComponent("slskd.yml")
            try writeConfig(to: config, username: username, password: password)

            let p = Process()
            p.executableURL = bin
            p.currentDirectoryURL = bin.deletingLastPathComponent()
            p.arguments = ["--app-dir", appDir.path, "--config", config.path]
            var env = ProcessInfo.processInfo.environment
            env["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
            p.environment = env
            let logURL = appDir.appendingPathComponent("slskd.log")
            fm.createFile(atPath: logURL.path, contents: nil)
            if let log = try? FileHandle(forWritingTo: logURL) {
                p.standardOutput = log
                p.standardError = log
            }
            p.terminationHandler = { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, !self.stopping else { return }
                    self.status = .failed("Motoren stoppede uventet – se slskd.log")
                    self.process = nil
                }
            }
            try p.run()
            process = p
            try? String(p.processIdentifier).write(to: pidFile, atomically: true, encoding: .utf8)
        } catch {
            status = .failed("Kunne ikke starte motoren: \(error.localizedDescription)")
            return
        }

        let c = SlskdClient(port: Self.httpPort, apiKey: apiKey)
        client = c

        // Vent på at motoren svarer (første start kan tage lidt tid)
        var ready = false
        for _ in 0..<120 {
            if await c.ping() { ready = true; break }
            if process == nil { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard ready else { status = .failed("Motoren svarer ikke – se slskd.log"); return }

        status = .loggingIn
        for _ in 0..<60 {
            if let s = try? await c.server(), s.isLoggedIn == true {
                status = .online
                watchConnection()
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        status = .failed("Kunne ikke logge ind – tjek brugernavn og adgangskode")
    }

    func stop() {
        stopping = true
        if let p = process, p.isRunning {
            p.terminate()
            let deadline = Date().addingTimeInterval(4)
            while p.isRunning && Date() < deadline { usleep(100_000) }
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
        process = nil
        try? fm.removeItem(at: pidFile)
        if case .failed = status {} else { status = .stopped }
    }

    /// Holder statuslinjen ærlig, hvis forbindelsen til Soulseek ryger.
    private func watchConnection() {
        Task { [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self = self, let c = self.client, self.process != nil else { return }
                let s = try? await c.server()
                let ok = s?.isLoggedIn == true
                if ok && self.status != .online { self.status = .online }
                if !ok && self.status == .online { self.status = .loggingIn }
            }
        }
    }

    /// Lukker en motor, der blev efterladt, hvis PolySeek tidligere gik ned.
    private func killStale() {
        guard let s = try? String(contentsOf: pidFile, encoding: .utf8),
              let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        // Tjek at PID'en stadig er en slskd, før den lukkes
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-p", String(pid), "-o", "comm="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        try? ps.run()
        ps.waitUntilExit()
        let name = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard name.lowercased().contains("slskd") else { try? fm.removeItem(at: pidFile); return }
        kill(pid, SIGTERM)
        usleep(500_000)
        try? fm.removeItem(at: pidFile)
    }

    private func writeConfig(to url: URL, username: String, password: String) throws {
        func q(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0].path
        let yml = """
        # Skrevet af PolySeek ved hver start – ret indstillinger i appen.
        soulseek:
          username: \(q(username))
          password: \(q(password))
          listen_port: \(Self.soulseekPort)
          description: "PolySeek"
        directories:
          downloads: \(q(desktop))
          incomplete: \(q(appDir.appendingPathComponent("incomplete").path))
        web:
          port: \(Self.httpPort)
          https:
            disabled: true
          authentication:
            disabled: false
            api_keys:
              polyseek:
                key: \(q(apiKey))
                role: administrator
                cidr: "127.0.0.1/32,::1/128"
        """
        try yml.write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
