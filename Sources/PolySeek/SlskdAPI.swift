import Foundation

// MARK: - Modeller for slskd's REST-API (/api/v0)

struct SearchRequest: Encodable {
    let id: String
    let searchText: String
    let searchTimeout: Int
    let responseLimit: Int
    let fileLimit: Int
    let filterResponses: Bool
    let minimumResponseFileCount: Int
}

struct SearchState: Decodable {
    let id: String
    let isComplete: Bool
    let responses: [SearchResponse]?
    let responseCount: Int?
    let fileCount: Int?
    let state: String?
}

struct SearchResponse: Decodable {
    let username: String
    let files: [SearchFile]?
    let hasFreeUploadSlot: Bool?
    let queueLength: Int?
    let uploadSpeed: Int?
}

struct SearchFile: Decodable {
    let filename: String
    let size: Int64
    let `extension`: String?
    let bitRate: Int?
    let bitDepth: Int?
    let sampleRate: Int?
    let length: Int?

    enum CodingKeys: String, CodingKey { case filename, size, `extension`, bitRate, bitDepth, sampleRate, length }

    // tolerant: en enkelt mærkelig fil må ikke vælte hele svaret
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filename = (try? c.decode(String.self, forKey: .filename)) ?? ""
        size = (try? c.decode(Int64.self, forKey: .size)) ?? 0
        `extension` = try? c.decode(String.self, forKey: .`extension`)
        bitRate = try? c.decode(Int.self, forKey: .bitRate)
        bitDepth = try? c.decode(Int.self, forKey: .bitDepth)
        sampleRate = try? c.decode(Int.self, forKey: .sampleRate)
        length = try? c.decode(Int.self, forKey: .length)
    }
}

struct DownloadRequestFile: Encodable {
    let filename: String
    let size: Int64
}

struct UserTransfers: Decodable {
    let username: String
    let directories: [TransferDirectory]?
}

struct TransferDirectory: Decodable {
    let directory: String
    let files: [TransferFile]?
}

struct TransferFile: Decodable {
    let id: String
    let filename: String
    let size: Int64
    let state: String
    let bytesTransferred: Int64?
    let averageSpeed: Double?
}

struct ServerState: Decodable {
    let isConnected: Bool?
    let isLoggedIn: Bool?
    let state: String?
}

// MARK: - Klient

enum SlskdError: LocalizedError {
    case http(Int, String)
    var errorDescription: String? {
        switch self {
        case .http(let code, let body): return "slskd svarede \(code): \(body.prefix(200))"
        }
    }
}

/// Taler med den slskd-motor, appen selv har startet på 127.0.0.1.
final class SlskdClient {
    let base: URL
    private let apiKey: String
    private let session: URLSession

    init(port: Int, apiKey: String) {
        base = URL(string: "http://127.0.0.1:\(port)/api/v0")!
        self.apiKey = apiKey
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        session = URLSession(configuration: c)
    }

    private func raw(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw SlskdError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await raw("GET", path))
    }

    // Motor og forbindelse
    func ping() async -> Bool { (try? await raw("GET", "application")) != nil }
    func server() async throws -> ServerState { try await get("server") }

    // Søgning
    func startSearch(_ r: SearchRequest) async throws {
        _ = try await raw("POST", "searches", body: try JSONEncoder().encode(r))
    }
    func searchState(_ id: String) async throws -> SearchState { try await get("searches/\(id)") }
    func responses(_ id: String) async throws -> [SearchResponse] { try await get("searches/\(id)/responses") }
    /// rå svar (gemmes til fejlsøgning)
    func responsesRaw(_ id: String) async throws -> Data { try await raw("GET", "searches/\(id)/responses") }
    /// ældre/andre versioner: svarene ligger i selve søgningen
    func searchWithResponsesRaw(_ id: String) async throws -> Data {
        var req = URLRequest(url: URL(string: base.absoluteString + "/searches/\(id)?includeResponses=true")!)
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        let (data, _) = try await session.data(for: req)
        return data
    }
    func deleteSearch(_ id: String) async { _ = try? await raw("DELETE", "searches/\(id)") }
    /// stop en søgning, der stadig får svar – først derefter gemmer slskd svarene
    func stopSearch(_ id: String) async { _ = try? await raw("PUT", "searches/\(id)") }

    // Overførsler
    func enqueue(user: String, files: [DownloadRequestFile]) async throws {
        let path = "transfers/downloads/" + (user.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? user)
        var req = URLRequest(url: URL(string: base.absoluteString + "/" + path)!)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(files)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw SlskdError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
    }
    func downloads() async throws -> [UserTransfers] { try await get("transfers/downloads") }

    /// Stopper en overførsel og fjerner den fra motorens liste.
    func cancel(user: String, id: String) async {
        let u = user.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? user
        guard let url = URL(string: base.absoluteString + "/transfers/downloads/\(u)/\(id)?remove=true") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        _ = try? await session.data(for: req)
    }
}
