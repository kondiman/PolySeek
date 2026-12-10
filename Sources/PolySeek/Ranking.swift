import Foundation

enum AudioFormat: String, CaseIterable, Identifiable, Codable {
    case lossless = "WAV/AIFF"
    case flac = "FLAC"
    case mp3 = "MP3"
    var id: String { rawValue }

    static func from(ext: String) -> AudioFormat? {
        switch ext {
        case "wav", "aif", "aiff": return .lossless
        case "flac": return .flac
        case "mp3": return .mp3
        default: return nil
        }
    }
}

/// Ét færdigt match: et album (en mappe hos én kilde) eller ét enkelt nummer.
struct Match: Identifiable {
    let id = UUID()
    let username: String            // vises ikke – bruges kun til at hente
    let title: String
    let files: [SearchFile]         // alt der skal hentes (lyd + evt. cover)
    let trackCount: Int
    let expectedTracks: Int
    let format: String              // "FLAC", "WAV", "AIFF", "MP3"
    let qualityText: String         // "16 bit / 44,1 kHz" eller "320 kbps"
    let totalBytes: Int64
    let uploadSpeed: Int
    let freeSlot: Bool
    let queueLength: Int
    let score: Double               // 0…1
    let isTrack: Bool

    var dots: Int { max(1, min(5, Int((score * 5).rounded()))) }
    var isComplete: Bool { trackCount >= expectedTracks }
}

struct SearchCriteria {
    let artist: String
    let album: String
    let track: String
    let formats: Set<AudioFormat>
    let minKbps: Int

    var queryText: String {
        let words = Ranking.tokens(artist + " " + album + " " + track)
        return words.joined(separator: " ")
    }
}

enum Ranking {
    static let maxResults = 25
    private static let imageExts: Set<String> = ["jpg", "jpeg", "png"]

    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let mapped = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped)
    }

    static func tokens(_ s: String) -> [String] {
        normalize(s).split(separator: " ").map(String.init).filter { $0.count >= 2 }
    }

    private static func ext(of f: SearchFile) -> String {
        if let e = f.`extension`, !e.isEmpty { return e.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
        return (f.filename as NSString).pathExtension.lowercased()
    }

    /// Soulseek bruger \ som skilletegn
    private static func split(_ path: String) -> (dir: String, name: String) {
        if let r = path.range(of: "\\", options: .backwards) {
            return (String(path[..<r.lowerBound]), String(path[r.upperBound...]))
        }
        return ("", path)
    }

    private static func lastComponent(_ dir: String) -> String {
        dir.split(separator: "\\").last.map(String.init) ?? dir
    }

    private static func containsAll(_ hay: String, _ needles: [String]) -> Bool {
        let h = " " + normalize(hay) + " "
        return needles.allSatisfy { h.contains(" " + $0 + " ") || h.contains($0) }
    }

    private static func accepted(_ f: SearchFile, _ c: SearchCriteria) -> AudioFormat? {
        guard let fmt = AudioFormat.from(ext: ext(of: f)), c.formats.contains(fmt) else { return nil }
        if fmt == .mp3 {
            guard let br = f.bitRate, br >= c.minKbps else { return nil }
        }
        return fmt
    }

    // MARK: Kvalitet

    private static func qualityScore(_ f: SearchFile) -> Double {
        let e = ext(of: f)
        switch AudioFormat.from(ext: e) {
        case .lossless: return (f.bitDepth ?? 16) >= 24 ? 1.0 : 0.93
        case .flac:     return (f.bitDepth ?? 16) >= 24 ? 0.98 : 0.9
        case .mp3:
            let br = f.bitRate ?? 128
            if br >= 320 { return 0.72 }
            if br >= 256 { return 0.64 }
            if br >= 192 { return 0.56 }
            return 0.46
        case .none: return 0
        }
    }

    private static func qualityText(_ f: SearchFile) -> String {
        if AudioFormat.from(ext: ext(of: f)) == .mp3 {
            return "\(f.bitRate ?? 0) kbps"
        }
        // kort som i listen: 16/44.1 eller 24/96
        var parts: [String] = []
        if let d = f.bitDepth, d > 0 { parts.append("\(d)") }
        if let r = f.sampleRate, r > 0 {
            let khz = Double(r) / 1000
            parts.append(khz == khz.rounded() ? String(Int(khz)) : String(format: "%.1f", khz))
        }
        if parts.count == 1, f.bitDepth == nil { return parts[0] + " khz" }
        return parts.isEmpty ? "lossless" : parts.joined(separator: "/")
    }

    private static func formatName(_ f: SearchFile) -> String {
        switch ext(of: f) {
        case "wav": return "WAV"
        case "aif", "aiff": return "AIFF"
        case "flac": return "FLAC"
        default: return "MP3"
        }
    }

    private static func availability(speed: Int, free: Bool, queue: Int) -> Double {
        // 50 KB/s ≈ 0, 5 MB/s+ ≈ 1 (logaritmisk)
        let s = max(0, min(1, log10(max(Double(speed), 1) / 50_000) / 2))
        let q = free ? 1.0 : max(0, 1 - Double(queue) / 20)
        return 0.6 * s + 0.4 * q
    }

    // MARK: Rangering

    static func rank(_ responses: [SearchResponse], _ c: SearchCriteria) -> [Match] {
        c.track.trimmingCharacters(in: .whitespaces).isEmpty ? albums(responses, c) : tracks(responses, c)
    }

    private static func albums(_ responses: [SearchResponse], _ c: SearchCriteria) -> [Match] {
        let artistT = tokens(c.artist), albumT = tokens(c.album)

        struct Group { var audio: [SearchFile] = []; var images: [SearchFile] = []; let resp: SearchResponse; let dir: String }
        var groups: [Group] = []

        for r in responses {
            var byDir: [String: Group] = [:]
            for f in r.files ?? [] {
                let (dir, _) = split(f.filename)
                let e = ext(of: f)
                if imageExts.contains(e) {
                    byDir[dir, default: Group(resp: r, dir: dir)].images.append(f)
                } else if accepted(f, c) != nil {
                    byDir[dir, default: Group(resp: r, dir: dir)].audio.append(f)
                }
            }
            for g in byDir.values where !g.audio.isEmpty {
                // Mappen skal handle om albummet, og kunstneren skal findes i stien eller filnavnene
                guard albumT.isEmpty || containsAll(g.dir, albumT) else { continue }
                let artistOK = artistT.isEmpty || containsAll(g.dir, artistT) ||
                    g.audio.contains { containsAll($0.filename, artistT) }
                guard artistOK else { continue }
                groups.append(g)
            }
        }
        guard !groups.isEmpty else { return [] }

        // Forventet antal numre = det hyppigste antal blandt kilderne (typetal)
        var counts: [Int: Int] = [:]
        for g in groups { counts[g.audio.count, default: 0] += 1 }
        let expected = counts.max { a, b in a.value == b.value ? a.key < b.key : a.value < b.value }?.key ?? 1

        var matches: [Match] = groups.map { g -> Match in
            // Brug det hyppigste format i mappen, så et album ikke blandes
            var byFmt: [String: [SearchFile]] = [:]
            for f in g.audio { byFmt[formatName(f), default: []].append(f) }
            let (fmt, audio) = byFmt.max { $0.value.count < $1.value.count }!
            let sample = audio.max { qualityScore($0) < qualityScore($1) }!
            let quality = audio.map(qualityScore).reduce(0, +) / Double(audio.count)
            let completeness = min(1, Double(audio.count) / Double(max(expected, 1)))
            let avail = availability(speed: g.resp.uploadSpeed ?? 0, free: g.resp.hasFreeUploadSlot ?? false,
                                     queue: g.resp.queueLength ?? 0)
            let score = 0.42 * quality + 0.36 * completeness + 0.22 * avail
            let files = audio + g.images
            return Match(username: g.resp.username, title: lastComponent(g.dir), files: files,
                         trackCount: audio.count, expectedTracks: expected, format: fmt,
                         qualityText: qualityText(sample), totalBytes: files.reduce(0) { $0 + $1.size },
                         uploadSpeed: g.resp.uploadSpeed ?? 0, freeSlot: g.resp.hasFreeUploadSlot ?? false,
                         queueLength: g.resp.queueLength ?? 0, score: score, isTrack: false)
        }
        matches.sort { $0.score > $1.score }
        return Array(matches.prefix(maxResults))
    }

    private static func tracks(_ responses: [SearchResponse], _ c: SearchCriteria) -> [Match] {
        let artistT = tokens(c.artist), trackT = tokens(c.track)
        var out: [Match] = []
        for r in responses {
            for f in r.files ?? [] {
                guard accepted(f, c) != nil else { continue }
                let (_, name) = split(f.filename)
                guard containsAll(name, trackT), artistT.isEmpty || containsAll(f.filename, artistT) else { continue }
                let avail = availability(speed: r.uploadSpeed ?? 0, free: r.hasFreeUploadSlot ?? false, queue: r.queueLength ?? 0)
                let score = 0.6 * qualityScore(f) + 0.4 * avail
                out.append(Match(username: r.username, title: (name as NSString).deletingPathExtension, files: [f],
                                 trackCount: 1, expectedTracks: 1, format: formatName(f), qualityText: qualityText(f),
                                 totalBytes: f.size, uploadSpeed: r.uploadSpeed ?? 0, freeSlot: r.hasFreeUploadSlot ?? false,
                                 queueLength: r.queueLength ?? 0, score: score, isTrack: true))
            }
        }
        out.sort { $0.score > $1.score }
        return Array(out.prefix(maxResults))
    }
}
