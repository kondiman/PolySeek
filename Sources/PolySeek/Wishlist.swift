import Foundation

/// en linje på huskelisten
struct WishItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var artist: String
    var album: String
    var added = Date()
    var fromDiscogs = false
    var cover: String? = nil      // lille forside (fra discogs-siden eller cover art archive)

    var display: String { album.isEmpty ? artist : artist + " – " + album }
}

/// huskelisten gemmes lokalt, så den overlever genstart
enum WishStore {
    private static let key = "wishlist"

    static func load() -> [WishItem] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([WishItem].self, from: d) else { return [] }
        return items
    }

    static func save(_ items: [WishItem]) {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

/// polyseek://search?artist=…&album=…   → åbn og søg
/// polyseek://add?artist=…&album=…      → læg på huskelisten (uden at vise den)
struct PolySeekLink {
    enum Action { case search, add }
    let action: Action
    let artist: String
    let album: String
    let cover: String?

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "polyseek",
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let verb = (c.host ?? c.path.replacingOccurrences(of: "/", with: "")).lowercased()
        switch verb {
        case "search": action = .search
        case "add": action = .add
        default: return nil
        }
        func value(_ name: String) -> String {
            (c.queryItems?.first { $0.name == name }?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        artist = value("artist")
        album = value("album")
        let coverText = value("cover")
        cover = coverText.hasPrefix("https://") ? coverText : nil
        guard !artist.isEmpty || !album.isEmpty else { return nil }
    }
}
