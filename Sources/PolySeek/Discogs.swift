import Foundation
import Security

/// Henter kunstnerens udgivelser fra Discogs (bedre til elektronisk musik: ep'er, 12", white labels).
/// Kræver en gratis personlig token fra discogs.com/settings/developers – ellers bruges MusicBrainz.
enum Discogs {
    private struct Search: Decodable {
        struct Result: Decodable { let id: Int; let title: String }
        let results: [Result]
    }
    private struct ArtistReleases: Decodable {
        struct Pagination: Decodable { let page: Int; let pages: Int }
        struct Item: Decodable {
            let id: Int
            let title: String
            let year: Int?
            let type: String?      // "master" eller "release"
            let role: String?      // "Main", "Appearance", "Remix" …
            let format: String?
        }
        let pagination: Pagination?
        let releases: [Item]
    }

    // token gemmes i nøgleringen
    private static let service = "dk.polyseek.discogs"

    static var token: String? {
        get {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
                  let d = out as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
            return s
        }
        set {
            let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
            SecItemDelete(base as CFDictionary)
            guard let v = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
            var add = base
            add[kSecAttrAccount as String] = "token"
            add[kSecValueData as String] = Data(v.utf8)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private static func get<T: Decodable>(_ url: URL, token: String) async throws -> T {
        var req = URLRequest(url: url)
        req.setValue("PolySeek/0.3 +https://github.com/kondiman/PolySeek", forHTTPHeaderField: "User-Agent")
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        var lastError: Error = URLError(.badServerResponse)
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(nanoseconds: UInt64(attempt) * 2_000_000_000) }
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 { return try JSONDecoder().decode(T.self, from: data) }
            if code == 401 { throw URLError(.userAuthenticationRequired) }   // forkert token
            lastError = URLError(.badServerResponse)
            if code != 429 && code < 500 { break }
        }
        throw lastError
    }

    /// udgivelserne og linket til kunstnerens side på discogs (skal vises ved dataene)
    static func albums(for artistName: String, token: String) async throws -> (albums: [MBAlbum], page: URL?) {
        var c = URLComponents(string: "https://api.discogs.com/database/search")!
        c.queryItems = [URLQueryItem(name: "q", value: artistName),
                        URLQueryItem(name: "type", value: "artist"),
                        URLQueryItem(name: "per_page", value: "5")]
        let found: Search = try await get(c.url!, token: token)
        let wanted = Ranking.normalize(artistName).trimmingCharacters(in: .whitespaces)
        // foretræk præcist navn (discogs skriver dubletter som "Navn (2)")
        guard let artist = found.results.first(where: {
            Ranking.normalize($0.title.replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression))
                .trimmingCharacters(in: .whitespaces) == wanted
        }) ?? found.results.first else { return ([], nil) }
        let artistPage = URL(string: "https://www.discogs.com/artist/\(artist.id)")

        var items: [ArtistReleases.Item] = []
        var page = 1
        while page <= 4 {   // højst 400 udgivelser
            var rc = URLComponents(string: "https://api.discogs.com/artists/\(artist.id)/releases")!
            rc.queryItems = [URLQueryItem(name: "sort", value: "year"),
                             URLQueryItem(name: "sort_order", value: "asc"),
                             URLQueryItem(name: "per_page", value: "100"),
                             URLQueryItem(name: "page", value: String(page))]
            let r: ArtistReleases = try await get(rc.url!, token: token)
            items += r.releases
            guard let p = r.pagination, p.page < p.pages else { break }
            page += 1
        }

        // kun kunstnerens egne udgivelser; én række pr. titel (master frem for enkelt-udgave)
        var seen = Set<String>()
        var out: [MBAlbum] = []
        for it in items where (it.role ?? "Main") == "Main" {
            let key = Ranking.normalize(it.title).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            let f = (it.format ?? "").lowercased()
            var kind = ""
            if f.contains("single") { kind = "Single" }
            else if f.contains("ep") || f.contains("12\"") || f.contains("10\"") { kind = "EP" }
            else if f.contains("comp") { kind = "Opsamling" }
            out.append(MBAlbum(id: "discogs-\(it.id)", title: it.title, year: it.year.map(String.init) ?? "", kind: kind))
        }
        // albums først, så ep'er og resten – hver gruppe efter år
        let sorted = out.sorted {
            let a = $0.kind.isEmpty ? 0 : 1, b = $1.kind.isEmpty ? 0 : 1
            if a != b { return a < b }
            return ($0.year.isEmpty ? "9999" : $0.year) < ($1.year.isEmpty ? "9999" : $1.year)
        }
        return (sorted, artistPage)
    }
}
