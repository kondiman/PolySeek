import Foundation

/// En udgivelse fra kunstnerens diskografi.
struct MBAlbum: Identifiable, Equatable {
    let id: String
    let title: String
    let year: String
    let kind: String     // "" for almindeligt album, ellers fx "EP", "Live", "Opsamling"
}

/// Henter kunstnerens albums fra MusicBrainz (gratis, åben database – ingen nøgle).
enum MusicBrainz {
    private struct ArtistSearch: Decodable {
        struct Artist: Decodable { let id: String; let name: String; let score: Int? }
        let artists: [Artist]
    }
    private struct ReleaseGroups: Decodable {
        struct RG: Decodable {
            let id: String
            let title: String
            let primaryType: String?
            let secondaryTypes: [String]?
            let firstReleaseDate: String?
            enum CodingKeys: String, CodingKey {
                case id, title
                case primaryType = "primary-type"
                case secondaryTypes = "secondary-types"
                case firstReleaseDate = "first-release-date"
            }
        }
        let releaseGroups: [RG]
        let releaseGroupCount: Int?
        enum CodingKeys: String, CodingKey {
            case releaseGroups = "release-groups"
            case releaseGroupCount = "release-group-count"
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        // MusicBrainz kræver en beskrivende User-Agent
        // MusicBrainz kræver navn, version og en kontakt – ellers bliver man afvist
        c.httpAdditionalHeaders = ["User-Agent": "PolySeek/0.4 ( https://github.com/kondiman/PolySeek )", "Accept": "application/json"]
        return URLSession(configuration: c)
    }()

    /// henter med op til 3 forsøg, hvis MusicBrainz har travlt (503) eller forbindelsen hikker
    private static func get<T: Decodable>(_ url: URL) async throws -> T {
        var lastError: Error = URLError(.badServerResponse)
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000) }
            do {
                let (data, resp) = try await session.data(from: url)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 { return try JSONDecoder().decode(T.self, from: data) }
                lastError = URLError(.badServerResponse)
                if code != 503 && code != 429 { break }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static let typeNames: [String: String] = [
        "Live": "Live", "Compilation": "Opsamling", "Remix": "Remix", "Soundtrack": "Soundtrack",
        "DJ-mix": "DJ-mix", "Mixtape/Street": "Mixtape", "Demo": "Demo",
    ]

    static func albums(for artistName: String) async throws -> [MBAlbum] {
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/artist/")!
        c.queryItems = [URLQueryItem(name: "query", value: "artist:\"\(artistName)\""),
                        URLQueryItem(name: "fmt", value: "json"),
                        URLQueryItem(name: "limit", value: "5")]
        let found: ArtistSearch = try await get(c.url!)
        guard let artist = found.artists.max(by: { ($0.score ?? 0) < ($1.score ?? 0) }) else { return [] }

        // MusicBrainz tillader ca. 1 forespørgsel i sekundet
        try await Task.sleep(nanoseconds: 1_100_000_000)

        var all: [ReleaseGroups.RG] = []
        var offset = 0
        repeat {
            var rc = URLComponents(string: "https://musicbrainz.org/ws/2/release-group")!
            rc.queryItems = [URLQueryItem(name: "artist", value: artist.id),
                             URLQueryItem(name: "type", value: "album|ep"),
                             URLQueryItem(name: "fmt", value: "json"),
                             URLQueryItem(name: "limit", value: "100"),
                             URLQueryItem(name: "offset", value: String(offset))]
            let page: ReleaseGroups = try await get(rc.url!)
            all += page.releaseGroups
            offset += page.releaseGroups.count
            if page.releaseGroups.isEmpty || offset >= (page.releaseGroupCount ?? 0) || offset >= 300 { break }
            try await Task.sleep(nanoseconds: 1_100_000_000)
        } while true

        let albums = all.map { rg -> MBAlbum in
            var kind = ""
            if let sec = rg.secondaryTypes?.first { kind = typeNames[sec] ?? sec }
            else if rg.primaryType == "EP" { kind = "EP" }
            return MBAlbum(id: rg.id, title: rg.title, year: String((rg.firstReleaseDate ?? "").prefix(4)), kind: kind)
        }
        // Almindelige studiealbums først, derefter resten – hver gruppe i udgivelsesrækkefølge
        return albums.sorted {
            let a = $0.kind.isEmpty ? 0 : 1, b = $1.kind.isEmpty ? 0 : 1
            if a != b { return a < b }
            let ya = $0.year.isEmpty ? "9999" : $0.year, yb = $1.year.isEmpty ? "9999" : $1.year
            return ya == yb ? $0.title < $1.title : ya < yb
        }
    }

    private struct RGSearch: Decodable {
        struct RG: Decodable { let id: String; let score: Int? }
        let releaseGroups: [RG]
        enum CodingKeys: String, CodingKey { case releaseGroups = "release-groups" }
    }

    /// lille forside til huskelisten: find albummet og brug Cover Art Archives thumbnail
    static func coverURL(artist: String, album: String) async -> URL? {
        guard !album.isEmpty else { return nil }
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "") }
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/")!
        c.queryItems = [URLQueryItem(name: "query", value: "releasegroup:\"\(esc(album))\" AND artist:\"\(esc(artist))\""),
                        URLQueryItem(name: "fmt", value: "json"),
                        URLQueryItem(name: "limit", value: "3")]
        guard let found: RGSearch = try? await get(c.url!) else { return nil }
        for rg in found.releaseGroups where (rg.score ?? 0) >= 80 {
            let url = URL(string: "https://coverartarchive.org/release-group/\(rg.id)/front-250")!
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            if let (_, resp) = try? await session.data(for: req),
               let code = (resp as? HTTPURLResponse)?.statusCode, code < 400 {
                return url
            }
        }
        return nil
    }
}
