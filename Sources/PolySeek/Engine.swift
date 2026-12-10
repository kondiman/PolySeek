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
            case .stopped: return "not connected"
            case .starting: return "starting engine …"
            case .loggingIn: return "logging in …"
            case .online: return "connected"
            case .failed(let why): return why
            }
        }
    }

    @Published private(set) var status: Status = .stopped
    private(set) var client: SlskdClient?

    static let httpPort = 5039          // kun på 127.0.0.1

    private var process: Process?
    private var stopping = false
    private var generation = 0          // så en gammel opstart ikke blander sig i en ny
    private let fm = FileManager.default

    private var appDir: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolySeek/slskd", isDirectory: true)
    }
    private var pidFile: URL { appDir.appendingPathComponent("slskd.pid") }
    var logURL: URL { appDir.appendingPathComponent("slskd.log") }

    func openLog() {
        if fm.fileExists(atPath: logURL.path) { NSWorkspace.shared.open(logURL) }
        else { NSWorkspace.shared.open(appDir) }
    }

    /// Den mest sigende fejllinje fra motorens log.
    func lastLogError() -> String {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return "no log" }
        let clean = text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        let lines = clean.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let keys = ["rror", "xception", "atal", "nvalid", "denied", "not writable", "failed", "Failed", "refused"]
        let hit = lines.last(where: { l in keys.contains { l.contains($0) } }) ?? lines.last ?? "no log"
        return String(hit.prefix(160))
    }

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

    func start(username: String, password: String, settings: AppSettings) async {
        stop()
        stopping = false
        generation += 1
        let gen = generation
        guard let bin = binary else {
            status = .failed("engine (slskd) missing – build with build.sh")
            return
        }
        status = .starting

        // Opret download-mappen og spørg om adgang i PolySeeks eget navn, før motoren skal skrive dér
        try? fm.createDirectory(at: settings.downloadFolder, withIntermediateDirectories: true)
        let probe = settings.downloadFolder.appendingPathComponent(".polyseek-test")
        if (try? Data().write(to: probe)) == nil {
            status = .failed("no access to " + settings.downloadDisplay + " – choose another folder in settings")
            return
        }
        try? fm.removeItem(at: probe)

        do {
            try fm.createDirectory(at: appDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: appDir.appendingPathComponent("incomplete"), withIntermediateDirectories: true)
            killStale()
            let config = appDir.appendingPathComponent("slskd.yml")
            try writeConfig(to: config, username: username, password: password, settings: settings)

            let p = Process()
            p.executableURL = bin
            p.currentDirectoryURL = bin.deletingLastPathComponent()
            p.arguments = ["--app-dir", appDir.path, "--config", config.path]
            var env = ProcessInfo.processInfo.environment
            env["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
            p.environment = env
            fm.createFile(atPath: logURL.path, contents: nil)
            if let log = try? FileHandle(forWritingTo: logURL) {
                p.standardOutput = log
                p.standardError = log
            }
            p.terminationHandler = { [weak self] proc in
                Task { @MainActor in
                    // Kun hvis det er den motor, der kører nu – ikke en gammel, vi selv har lukket
                    guard let self = self, self.process === proc, !self.stopping else { return }
                    self.process = nil
                    self.status = .failed("engine stopped: " + self.lastLogError())
                }
            }
            try p.run()
            process = p
            try? String(p.processIdentifier).write(to: pidFile, atomically: true, encoding: .utf8)
        } catch {
            status = .failed("could not start engine: \(error.localizedDescription)")
            return
        }

        let c = SlskdClient(port: Self.httpPort, apiKey: apiKey)
        client = c

        // Vent på at motoren svarer (første start kan tage lidt tid)
        var ready = false
        for _ in 0..<120 {
            if await c.ping() { ready = true; break }
            if process == nil || gen != generation { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard ready else { status = .failed("engine not responding: " + lastLogError()); return }

        status = .loggingIn
        for _ in 0..<60 {
            if process == nil || gen != generation { return }
            if let s = try? await c.server(), s.isLoggedIn == true {
                status = .online
                watchConnection()
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard gen == generation else { return }
        status = .failed("login failed: " + lastLogError())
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

    private func writeConfig(to url: URL, username: String, password: String, settings: AppSettings) throws {
        func q(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var shares = ""
        if settings.shareEnabled, let share = settings.shareFolder {
            shares = "shares:\n  directories:\n    - \(q(share.path))\n"
        }
        let yml = """
        # Skrevet af PolySeek ved hver start – ret indstillinger i appen.
        soulseek:
          username: \(q(username))
          password: \(q(password))
          listen_port: \(settings.port)
          description: "PolySeek"
        directories:
          downloads: \(q(settings.downloadFolder.path))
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
        try (yml + "\n" + shares).write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
