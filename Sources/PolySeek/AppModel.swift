import Foundation
import AppKit
import Combine

/// Én hentning, som PolySeek styrer (op til 5 kører ad gangen, resten venter).
struct DownloadJob: Identifiable {
    enum State: Equatable { case waiting, active, done, failed(String) }

    let id = UUID()
    let match: Match
    let folder: URL              // albummets mappe i download-mappen
    let folderExisted: Bool      // fandtes mappen før? Så slettes kun vores egne filer
    var state: State = .waiting
    var transferIDs: [String] = []
    var doneFiles = 0
    var bytes: Int64 = 0
    var speed: Double = 0

    var totalFiles: Int { match.files.count }
    var progress: Double { match.totalBytes > 0 ? min(1, Double(bytes) / Double(match.totalBytes)) : 0 }
}

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable { case idle, searching(seconds: Int, sources: Int), done(sources: Int, seconds: Int), failed(String) }

    // Søgefelter
    @Published var artist = "" { didSet { if artist != oldValue { artistChanged() } } }
    @Published var album = ""
    @Published var track = ""

    // Kvalitet
    @Published var formats: Set<AudioFormat> {
        didSet { UserDefaults.standard.set(formats.map(\.rawValue), forKey: "formats") }
    }
    @Published var minKbps: Int {
        didSet { UserDefaults.standard.set(minKbps, forKey: "minKbps") }
    }

    @Published private(set) var phase: Phase = .idle
    /// alle rangerede fund; listen viser de første `shown`
    @Published private(set) var allResults: [Match] = []
    @Published private(set) var shown = AppModel.pageSize
    static let pageSize = 25
    /// sortering ved klik på kolonneoverskrift
    enum SortKey { case match, quality, speed }
    @Published var sortKey: SortKey = .match
    var results: [Match] {
        let sorted: [Match]
        switch sortKey {
        case .match: sorted = allResults
        case .quality: sorted = allResults.sorted { $0.quality != $1.quality ? $0.quality > $1.quality : $0.score > $1.score }
        case .speed: sorted = allResults.sorted { $0.uploadSpeed != $1.uploadSpeed ? $0.uploadSpeed > $1.uploadSpeed : $0.score > $1.score }
        }
        return Array(sorted.prefix(shown))
    }
    var moreCount: Int { max(0, allResults.count - shown) }

    /// vis de næste 25 af de fund, der allerede er hentet
    func loadMore() { shown += Self.pageSize }
    /// hvor svarene forsvandt, hvis listen blev tom
    @Published private(set) var lastStats: RankStats?
    @Published private(set) var jobs: [DownloadJob] = []

    // Albumlisten fra MusicBrainz
    @Published private(set) var albumSuggestions: [MBAlbum] = []
    @Published private(set) var loadingAlbums = false
    @Published private(set) var albumsFailed = false
    /// husk listen et stykke tid (discogs: højst 6 timer – vi bruger 3)
    private var albumCache: [String: (albums: [MBAlbum], source: AlbumSource, at: Date)] = [:]
    private static let cacheLife: TimeInterval = 3 * 3600

    /// hvor albumlisten kommer fra – vises under listen med link
    enum AlbumSource: Equatable { case discogs(URL?), musicbrainz }
    @Published private(set) var albumSource: AlbumSource?
    private var albumsFor = ""

    @Published var showSettings = false

    // MARK: huskeliste (åbnes ved klik på lufthullerne)
    @Published var showWishlist = false
    @Published private(set) var wishlist: [WishItem] = WishStore.load()

    func addWish(artist: String, album: String, fromDiscogs: Bool = false, cover: String? = nil) {
        let a = artist.trimmingCharacters(in: .whitespaces), b = album.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty || !b.isEmpty else { return }
        // samme album skal ikke stå to gange
        if wishlist.contains(where: { $0.artist.lowercased() == a.lowercased() && $0.album.lowercased() == b.lowercased() }) { return }
        let item = WishItem(artist: a, album: b, fromDiscogs: fromDiscogs, cover: cover)
        wishlist.insert(item, at: 0)
        WishStore.save(wishlist)
        if cover == nil { findCover(for: item) }
    }

    /// slå forsiden op i baggrunden, hvis den ikke kom med fra discogs
    private func findCover(for item: WishItem) {
        Task {
            guard let url = await MusicBrainz.coverURL(artist: item.artist, album: item.album),
                  let i = wishlist.firstIndex(where: { $0.id == item.id }) else { return }
            wishlist[i].cover = url.absoluteString
            WishStore.save(wishlist)
        }
    }

    /// ældre linjer uden forside får en ved næste åbning (en ad gangen, MusicBrainz vil have ro)
    private var coverSweepDone = false
    func fillMissingCovers() {
        guard !coverSweepDone else { return }
        coverSweepDone = true
        let missing = wishlist.filter { $0.cover == nil && !$0.album.isEmpty }
        Task {
            for item in missing {
                if let url = await MusicBrainz.coverURL(artist: item.artist, album: item.album),
                   let i = wishlist.firstIndex(where: { $0.id == item.id }) {
                    wishlist[i].cover = url.absoluteString
                    WishStore.save(wishlist)
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }

    /// fritekst fra feltet i huskelisten: "kunstner – album" (eller kun kunstner)
    func addWish(text: String) {
        // del kun ved bindestreg med mellemrum omkring, så fx "jay-z" bevares
        let t = text.trimmingCharacters(in: .whitespaces)
        if let r = t.range(of: #"\s[–—-]\s"#, options: .regularExpression) {
            addWish(artist: String(t[..<r.lowerBound]), album: String(t[r.upperBound...]))
        } else {
            addWish(artist: t, album: "")
        }
    }

    func removeWish(_ item: WishItem) {
        wishlist.removeAll { $0.id == item.id }
        WishStore.save(wishlist)
    }

    /// dobbeltklik på huskelisten: sæt felterne og søg
    func searchWish(_ item: WishItem) {
        showWishlist = false
        openSearch(artist: item.artist, album: item.album)
    }

    // MARK: links fra discogs-udvidelsen

    private var pendingSearch = false

    func handle(_ link: PolySeekLink) {
        switch link.action {
        case .add: addWish(artist: link.artist, album: link.album, fromDiscogs: true, cover: link.cover)
        case .search: openSearch(artist: link.artist, album: link.album)
        }
    }

    /// udfyld felterne og søg – venter selv, hvis motoren ikke er klar endnu
    func openSearch(artist a: String, album b: String) {
        artist = a
        album = b
        track = ""
        fieldsUsed = false
        if canSearch {
            Task { await search() }
        } else {
            pendingSearch = true
        }
    }

    private func runPendingSearch() {
        guard pendingSearch, canSearch else { return }
        pendingSearch = false
        Task { await search() }
    }

    /// porttest via soulseeks egen tjeneste (slsknet.org/porttest.php)
    enum PortStatus: Equatable { case unknown, checking, open, closed, failed }
    @Published private(set) var portStatus: PortStatus = .unknown
    /// soulseeks eget svar (vises ved "?")
    @Published private(set) var portDetail = ""

    func checkPort() {
        let port = settings.port
        guard engine.status == .online else { portStatus = .unknown; return }
        portStatus = .checking
        Task {
            var c = URLComponents(string: "https://www.slsknet.org/porttest.php")!
            c.queryItems = [URLQueryItem(name: "port", value: String(port))]
            var req = URLRequest(url: c.url!)
            req.timeoutInterval = 20
            req.setValue("Mozilla/5.0 (Macintosh) PolySeek/0.3", forHTTPHeaderField: "User-Agent")
            do {
                let (data, _) = try await URLSession.shared.data(for: req)
                let raw = String(data: data, encoding: .utf8) ?? ""
                // fjern html og find selve linjen: "port: 50500/tcp open" eller "... closed"
                let plain = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                guard port == self.settings.port else { return }      // porten er skiftet imens
                self.portDetail = String(plain.prefix(200))
                let low = plain.lowercased()
                if low.range(of: "\(port)/tcp open") != nil { self.portStatus = .open }
                else if low.range(of: "\(port)/tcp closed") != nil { self.portStatus = .closed }
                else { self.portStatus = .failed }
            } catch {
                self.portDetail = error.localizedDescription
                self.portStatus = .failed
            }
        }
    }
    @Published private(set) var settings = AppSettings.load()
    /// sat efter en søgning: næste gang man går i artist-feltet, tømmes alle tre felter
    @Published var fieldsUsed = false
    let engine = Engine()

    static let searchSeconds = 10
    static let maxParallel = 5

    private var albumTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var engineSink: AnyCancellable?
    private var booted = false

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "formats")?.compactMap(AudioFormat.init(rawValue:)) ?? []
        formats = saved.isEmpty ? Set(AudioFormat.allCases) : Set(saved)
        let k = UserDefaults.standard.integer(forKey: "minKbps")
        minKbps = [160, 192, 320].contains(k) ? k : 320
        // Når motorens status skifter, skal vinduet også opdateres
        engineSink = engine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    // MARK: Start

    func boot() async {
        guard !booted else { return }
        booted = true
        DockIcon.update(downloading: false)
        if let login = Keychain.load() {
            await engine.start(username: login.username, password: login.password, settings: settings)
            checkPort()
            runPendingSearch()
        } else {
            showSettings = true
        }
    }

    /// gem og forbind igen (fra settings)
    func apply(username: String, password: String, settings new: AppSettings, discogsToken: String) async {
        Keychain.save(username: username, password: password)
        if (Discogs.token ?? "") != discogsToken {
            Discogs.token = discogsToken
            albumCache = [:]          // ny kilde: hent albumlister på ny
            albumSuggestions = []
            albumsFor = ""
        }
        new.save()
        settings = new
        showSettings = false
        portStatus = .unknown
        await engine.start(username: username, password: password, settings: new)
        checkPort()
        runPendingSearch()
    }

    /// ny kunstner: tøm artist, album og title, så man starter forfra
    func clearFieldsIfUsed() {
        guard fieldsUsed else { return }
        fieldsUsed = false
        artist = ""
        album = ""
        track = ""
    }

    var canSearch: Bool {
        if case .searching = phase { return false }
        return engine.status == .online && !artist.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: Søgning – venter hele tiden og viser så kun den færdige, rangerede liste

    func search() async {
        guard canSearch, let api = engine.client else { return }
        let criteria = SearchCriteria(artist: artist, album: album, track: track, formats: formats, minKbps: minKbps)
        let id = UUID().uuidString.lowercased()
        allResults = []
        shown = Self.pageSize
        phase = .searching(seconds: 0, sources: 0)
        let started = Date()
        do {
            try await api.startSearch(SearchRequest(
                id: id, searchText: criteria.queryText, searchTimeout: Self.searchSeconds * 1000,
                responseLimit: 500, fileLimit: 25_000, filterResponses: true, minimumResponseFileCount: 1))

            // slskd's tidsgrænse er tid UDEN nye svar, så en populær søgning kører videre.
            // Efter 10 sek. stopper vi den selv og venter, til slskd har gemt svarene.
            var sources = 0
            var stopped = false
            while true {
                try await Task.sleep(nanoseconds: 1_000_000_000)
                let s = try await api.searchState(id)
                sources = s.responseCount ?? sources
                let secs = Int(Date().timeIntervalSince(started))
                phase = .searching(seconds: min(secs, Self.searchSeconds), sources: sources)
                if s.isComplete { break }
                if secs >= Self.searchSeconds && !stopped {
                    await api.stopSearch(id)
                    stopped = true
                }
                if secs > Self.searchSeconds + 20 { break }
            }

            // hent svarene; er listen tom, selv om der kom svar, så prøv lidt endnu
            var raw = Data()
            var responses: [SearchResponse] = []
            for attempt in 0..<6 {
                raw = try await api.responsesRaw(id)
                responses = Self.decodeResponses(raw)
                if responses.isEmpty {
                    let full = try await api.searchWithResponsesRaw(id)
                    let alt = (try? JSONDecoder().decode(SearchState.self, from: full))?.responses ?? []
                    if !alt.isEmpty { responses = alt; raw = full }
                }
                if !responses.isEmpty || sources == 0 || attempt == 5 { break }
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
            saveLastSearch(raw)
            await api.deleteSearch(id)
            let ranked = Ranking.rank(responses, criteria)
            allResults = ranked.matches
            lastStats = ranked.stats
            fieldsUsed = true
            phase = .done(sources: responses.count, seconds: Int(Date().timeIntervalSince(started)))
        } catch {
            await api.deleteSearch(id)
            phase = .failed("search failed: \(error.localizedDescription)")
        }
    }

    /// læser svarene ét ad gangen, så ét mærkeligt svar ikke smider resten væk
    static func decodeResponses(_ data: Data) -> [SearchResponse] {
        if let all = try? JSONDecoder().decode([SearchResponse].self, from: data) { return all }
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        return arr.compactMap { item in
            guard let d = try? JSONSerialization.data(withJSONObject: item) else { return nil }
            return try? JSONDecoder().decode(SearchResponse.self, from: d)
        }
    }

    private func saveLastSearch(_ data: Data) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolySeek", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent("last-search.json"))
    }

    func showLastSearch() {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolySeek/last-search.json")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Hentning – dobbeltklik på en linje

    func download(_ m: Match) {
        // Samme album fra samme kilde kun én gang
        if jobs.contains(where: { $0.match.username == m.username && $0.match.title == m.title && $0.state != .done }) { return }
        // Motoren lægger filerne i en mappe i download-mappen med samme navn som kildens mappe
        let parts = (m.files.first?.filename ?? "").split(separator: "\\").map(String.init)
        let folderName = parts.count >= 2 ? parts[parts.count - 2] : m.title
        let folder = settings.downloadFolder.appendingPathComponent(folderName, isDirectory: true)
        let existed = FileManager.default.fileExists(atPath: folder.path)
        jobs.append(DownloadJob(match: m, folder: folder, folderExisted: existed))
        pump()
    }

    /// Starter ventende hentninger, så længe der er færre end 5 aktive.
    private func pump() {
        guard let api = engine.client else { return }
        let active = jobs.filter { $0.state == .active }.count
        var free = Self.maxParallel - active
        for i in jobs.indices where free > 0 && jobs[i].state == .waiting {
            jobs[i].state = .active
            free -= 1
            let job = jobs[i]
            Task {
                do {
                    try await api.enqueue(user: job.match.username,
                                          files: job.match.files.map { DownloadRequestFile(filename: $0.filename, size: $0.size) })
                } catch {
                    self.update(job.id) { $0.state = .failed("source refused") }
                    self.pump()
                }
            }
        }
        startPolling()
    }

    /// Stop: annullér hos motoren og læg det hentede i papirkurven.
    func stop(_ job: DownloadJob) {
        let current = jobs.first(where: { $0.id == job.id }) ?? job
        jobs.removeAll { $0.id == job.id }
        DockIcon.update(downloading: jobs.contains { $0.state == .active || $0.state == .waiting })
        DockIcon.badge(dockBadge)
        if current.state == .done { pump(); return }   // færdige fjernes bare fra listen
        guard let api = engine.client else { return }
        Task {
            // Find alle overførsler for dette album og stop dem
            if let all = try? await api.downloads() {
                let names = Set(current.match.files.map(\.filename))
                for u in all where u.username == current.match.username {
                    for d in u.directories ?? [] {
                        for f in d.files ?? [] where names.contains(f.filename) {
                            await api.cancel(user: u.username, id: f.id)
                        }
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
            self.trash(current)
            self.pump()
        }
    }

    /// samlet procent for alt, der hentes eller venter (vises på dock-ikonet)
    var dockBadge: String? {
        let running = jobs.filter { $0.state == .active || $0.state == .waiting }
        guard !running.isEmpty else { return nil }
        let total = running.reduce(Int64(0)) { $0 + $1.match.totalBytes }
        let done = running.reduce(Int64(0)) { $0 + min($1.bytes, $1.match.totalBytes) }
        let pct = total > 0 ? Int(Double(done) / Double(total) * 100) : 0
        return "\(min(pct, 99))%"
    }

    func clearFinished() {
        jobs.removeAll { if case .done = $0.state { return true }; return false }
    }

    private func trash(_ job: DownloadJob) {
        let fm = FileManager.default
        if !job.folderExisted {
            if fm.fileExists(atPath: job.folder.path) { try? fm.trashItem(at: job.folder, resultingItemURL: nil) }
        } else {
            for f in job.match.files {
                let name = f.filename.split(separator: "\\").last.map(String.init) ?? f.filename
                let url = job.folder.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) { try? fm.trashItem(at: url, resultingItemURL: nil) }
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout DownloadJob) -> Void) {
        if let i = jobs.firstIndex(where: { $0.id == id }) { change(&jobs[i]) }
    }

    // MARK: Fremskridt

    private func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while true {
                guard let self = self else { return }
                let busy = self.jobs.contains { $0.state == .active || $0.state == .waiting }
                DockIcon.update(downloading: busy)
                DockIcon.badge(self.dockBadge)
                if !busy { self.pollTask = nil; return }
                await self.refreshProgress()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func refreshProgress() async {
        guard let api = engine.client, let all = try? await api.downloads() else { return }
        for i in jobs.indices where jobs[i].state == .active {
            let names = Set(jobs[i].match.files.map(\.filename))
            var files: [TransferFile] = []
            for u in all where u.username == jobs[i].match.username {
                for d in u.directories ?? [] { files += (d.files ?? []).filter { names.contains($0.filename) } }
            }
            guard !files.isEmpty else { continue }
            let succeeded = files.filter { $0.state.contains("Succeeded") }
            let badWords = ["Errored", "Rejected", "Cancelled", "TimedOut", "Failed", "Aborted"]
            let failed = files.filter { f in badWords.contains { word in f.state.contains(word) } }
            jobs[i].transferIDs = files.map(\.id)
            jobs[i].doneFiles = succeeded.count
            jobs[i].bytes = files.reduce(0) { $0 + ($1.bytesTransferred ?? 0) }
            jobs[i].speed = files.filter { !$0.state.contains("Completed") }.reduce(0) { $0 + ($1.averageSpeed ?? 0) }
            if succeeded.count + failed.count >= jobs[i].totalFiles {
                jobs[i].state = failed.isEmpty ? .done : .failed("\(failed.count) of \(jobs[i].totalFiles) failed")
                jobs[i].speed = 0
            }
        }
        pump()
    }

    // MARK: Albumliste

    private func artistChanged() {
        albumTask?.cancel()
        albumSuggestions = []
        albumsFailed = false
        albumsFor = ""
        loadingAlbums = false
        let name = artist.trimmingCharacters(in: .whitespaces)
        guard name.count >= 2 else { return }
        loadAlbums(for: name, delay: 700_000_000)   // vent til man er færdig med at skrive
    }

    /// kaldes når man klikker i album-feltet: henter listen, hvis den mangler
    func loadAlbumsIfNeeded() {
        let name = artist.trimmingCharacters(in: .whitespaces)
        guard name.count >= 2, albumsFor != name.lowercased() || albumSuggestions.isEmpty, !loadingAlbums else { return }
        loadAlbums(for: name, delay: 0)
    }

    private func loadAlbums(for name: String, delay: UInt64) {
        let key = name.lowercased()
        if let cached = albumCache[key], !cached.albums.isEmpty, Date().timeIntervalSince(cached.at) < Self.cacheLife {
            albumSuggestions = cached.albums
            albumSource = cached.source
            albumsFor = key
            albumsFailed = false
            return
        }
        albumTask?.cancel()
        loadingAlbums = false
        albumTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled, let self = self else { return }
            self.loadingAlbums = true
            self.albumsFailed = false
            do {
                // discogs hvis der er en token, ellers musicbrainz
                let list: [MBAlbum]
                let source: AlbumSource
                if let token = Discogs.token {
                    let r = try await Discogs.albums(for: name, token: token)
                    list = r.albums
                    source = .discogs(r.page)
                } else {
                    list = try await MusicBrainz.albums(for: name)
                    source = .musicbrainz
                }
                guard !Task.isCancelled else { return }
                self.albumSuggestions = list
                self.albumSource = source
                self.albumsFor = key
                if !list.isEmpty { self.albumCache[key] = (list, source, Date()) }
            } catch {
                guard !Task.isCancelled else { return }
                self.albumsFailed = true
            }
            self.loadingAlbums = false
        }
    }

    func shutdown() {
        DockIcon.reset()
        engine.stop()
    }
}
