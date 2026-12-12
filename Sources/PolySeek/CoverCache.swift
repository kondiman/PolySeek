import AppKit

/// henter og gemmer de små forsider til huskelisten
/// (egen loader – AsyncImage på macOS 12 giver op i lister)
enum CoverCache {
    private static let memory = NSCache<NSURL, NSImage>()

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("PolySeek/covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.httpAdditionalHeaders = ["User-Agent": "PolySeek/0.4 ( https://github.com/kondiman/PolySeek )"]
        return URLSession(configuration: c)
    }()

    /// filnavn ud fra adressen (stabilt mellem genstarter)
    private static func file(for url: URL) -> URL {
        var h: UInt64 = 5381
        for b in url.absoluteString.utf8 { h = (h &* 33) &+ UInt64(b) }
        return folder.appendingPathComponent(String(h, radix: 16) + ".img")
    }

    static func image(for url: URL?) async -> NSImage? {
        guard let url = url else { return nil }
        if let img = memory.object(forKey: url as NSURL) { return img }

        let path = file(for: url)
        if let data = try? Data(contentsOf: path), let img = NSImage(data: data) {
            memory.setObject(img, forKey: url as NSURL)
            return img
        }
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            guard let (data, resp) = try? await session.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = NSImage(data: data) else { continue }
            try? data.write(to: path)
            memory.setObject(img, forKey: url as NSURL)
            return img
        }
        return nil
    }
}
