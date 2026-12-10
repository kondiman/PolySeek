import Foundation

/// Indstillinger, der vælges under poly seek › settings … (⌘,)
struct AppSettings: Equatable {
    var port: Int
    var downloadFolder: URL
    var shareEnabled: Bool
    var shareFolder: URL?

    static var defaultDownloads: URL {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolySeek", isDirectory: true)
    }

    static func load() -> AppSettings {
        let d = UserDefaults.standard
        let port = d.integer(forKey: "listenPort")
        let dl = d.string(forKey: "downloadFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        let share = d.string(forKey: "shareFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        return AppSettings(port: (1024...65535).contains(port) ? port : 50300,
                           downloadFolder: dl ?? defaultDownloads,
                           shareEnabled: d.bool(forKey: "shareEnabled") && share != nil,
                           shareFolder: share)
    }

    func save() {
        let d = UserDefaults.standard
        d.set(port, forKey: "listenPort")
        d.set(downloadFolder.path, forKey: "downloadFolder")
        d.set(shareEnabled, forKey: "shareEnabled")
        d.set(shareFolder?.path, forKey: "shareFolder")
    }

    /// kort visning, fx ~/music/polyseek
    var downloadDisplay: String { Self.short(downloadFolder) }

    static func short(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let p = url.path
        return (p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p).lowercased()
    }
}
