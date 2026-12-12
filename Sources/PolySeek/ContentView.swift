import SwiftUI
import AppKit

/// vinduet: header · search · albums · downloads – i polyplays look (960 × 800)
struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header()
                .padding(.top, 34)
            HLine().padding(.top, 18)
            SearchSection()
                .padding(.top, 22)
                .zIndex(10)                       // albumlisten skal ligge over resten
            HLine().padding(.top, 18)
            AlbumsSection()
                .padding(.top, 22)
                .frame(maxHeight: .infinity, alignment: .top)
            HLine().padding(.top, 16)
            DownloadsSection()
                .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .frame(width: PolySeekApp.size.width, height: PolySeekApp.size.height, alignment: .topLeading)
        .background(Theme.front.ignoresSafeArea())
        .foregroundColor(Theme.text)
        .overlay(alignment: .topLeading) {
            if model.showWishlist {
                WishlistPanel()
                    .padding(.leading, 28 + 240)
                    .padding(.top, 34 + 52 + 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: model.showWishlist)
        .sheet(isPresented: $model.showSettings) { SettingsView() }
        .task { await model.boot() }
    }
}

// MARK: - header

private struct Header: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("poly seek").font(Theme.font(28, .medium)).fixedSize()
                Text("soulseek search").font(Theme.font(12)).foregroundColor(Theme.secondary).fixedSize()
            }
            .frame(width: 240, alignment: .leading)
            // lufthullerne åbner huskelisten
            Vents()
                .contentShape(Rectangle())
                .onTapGesture { model.showWishlist.toggle() }
                .help(model.wishlist.isEmpty ? "list" : "list · \(model.wishlist.count)")
            Spacer(minLength: 16)
            Button { model.showSettings = true } label: {
                HStack(spacing: 8) {
                    SquareKey(on: false)
                    Text("settings").font(Theme.font(11)).fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("settings … (⌘,)")
            Spacer().frame(width: 22)
            Lamp(on: model.engine.status == .online)
                .help(model.engine.status.text)
            Text("on").font(Theme.font(11, .medium)).padding(.leading, 10).fixedSize()
        }
    }
}

// MARK: - search

private struct SearchSection: View {
    @EnvironmentObject private var model: AppModel

    private var searching: Bool { if case .searching = model.phase { return true } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "search")
            HStack(alignment: .top, spacing: 12) {
                // tre lige brede felter; tasterne har fast bredde
                SearchField(label: "artist", text: $model.artist, clearsOnFocus: true)
                    .frame(minWidth: 140, maxWidth: .infinity)
                AlbumField()
                    .frame(minWidth: 140, maxWidth: .infinity)
                SearchField(label: "title", text: $model.track, placeholder: "optional")
                    .frame(minWidth: 140, maxWidth: .infinity)
                keys
                    .layoutPriority(1)
            }
        }
    }

    private var keys: some View {
        VStack(alignment: .leading, spacing: 8) {
            KeyBankFrame {
                formatKey("wav", .lossless, "wav and aiff")
                formatKey("flac", .flac, "flac")
                formatKey("mp3", .mp3, "mp3")
                ConsoleKey(legend: .symbol("magnifyingglass"), lit: searching, accessibility: "search") {
                    Task { await model.search() }
                }
                .disabled(!model.canSearch)
                .opacity(model.canSearch || searching ? 1 : 0.45)
            }
            // min. bitrate: tre dioder centreret under mp3
            HStack(spacing: 0) {
                ForEach([160, 192, 320], id: \.self) { v in
                    Button { model.minKbps = v } label: {
                        VStack(spacing: 3) {
                            LED(on: model.minKbps == v)
                            Text("\(v)").font(Theme.font(9)).foregroundColor(Theme.secondary)
                        }
                        .frame(width: 19)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("minimum \(v) kbps")
                }
            }
            .frame(width: KeyBankMetrics.capW)
            .padding(.leading, 2 + KeyBankMetrics.gap + 2 * (KeyBankMetrics.capW + KeyBankMetrics.gap))
            .opacity(model.formats.contains(.mp3) ? 1 : 0.35)
            .disabled(!model.formats.contains(.mp3))
            .help("minimum mp3 bitrate")
        }
        .fixedSize()
    }

    private func formatKey(_ legend: String, _ f: AudioFormat, _ name: String) -> some View {
        ConsoleKey(legend: .text(legend), lit: model.formats.contains(f), accessibility: name) {
            var next = model.formats
            if next.contains(f) { next.remove(f) } else { next.insert(f) }
            if !next.isEmpty { model.formats = next }
        }
    }
}

/// hvidt felt, lodret centreret ud for tasterne, navnet under på linje med teksten i feltet
private struct SearchField: View {
    @EnvironmentObject private var model: AppModel
    let label: String
    @Binding var text: String
    var placeholder = ""
    var clearsOnFocus = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldBox(text: $text, placeholder: placeholder, focus: $focused)
                .padding(.top, (KeyBankMetrics.height - 32) / 2)
                .onSubmit { Task { await model.search() } }
            Text(label).font(Theme.font(11)).padding(.leading, 11)
        }
        .onChange(of: focused) { f in
            if f && clearsOnFocus { model.clearFieldsIfUsed() }
        }
    }
}

private struct FieldBox: View {
    @Binding var text: String
    var placeholder = ""
    var focus: FocusState<Bool>.Binding

    var body: some View {
        TextField(placeholder, text: $text)
            .focused(focus)
            .textFieldStyle(.plain)
            .font(Theme.font(13))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
            .background(RoundedRectangle(cornerRadius: 3).stroke(Color.white, lineWidth: 1).offset(y: 1))
    }
}

/// albumfeltet med rullelisten over kunstnerens udgivelser (musicbrainz)
private struct AlbumField: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var focused: Bool
    @State private var hoveringList = false

    private var filtered: [MBAlbum] {
        let q = Ranking.normalize(model.album).trimmingCharacters(in: .whitespaces)
        let list = model.albumSuggestions
        if q.isEmpty || list.contains(where: { $0.title == model.album }) { return list }
        return list.filter { Ranking.normalize($0.title).contains(q) }
    }

    private var showList: Bool { (focused || hoveringList) && (!filtered.isEmpty || model.loadingAlbums || model.albumsFailed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldBox(text: $model.album, placeholder: model.albumSuggestions.isEmpty ? "" : "choose or type", focus: $focused)
                .padding(.top, (KeyBankMetrics.height - 32) / 2)
                .onSubmit { Task { await model.search() } }
            HStack(spacing: 6) {
                Text("album").font(Theme.font(11))
                if model.loadingAlbums { ProgressView().controlSize(.mini) }
            }
            .padding(.leading, 11)
        }
        .onChange(of: focused) { f in if f { model.loadAlbumsIfNeeded() } }
        .overlay(alignment: .topLeading) {
            if showList {
                list
                    .offset(y: (KeyBankMetrics.height - 32) / 2 + 34)
                    .onHover { hoveringList = $0 }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.albumsFailed && filtered.isEmpty {
                Button { model.loadAlbumsIfNeeded() } label: {
                    Text("could not load releases – click to try again")
                        .font(Theme.font(11)).foregroundColor(Theme.secondary).padding(10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if filtered.isEmpty {
                Text("loading releases …").font(Theme.font(11)).foregroundColor(Theme.secondary).padding(10)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { a in
                            SuggestionRow(album: a) {
                                model.album = a.title
                                hoveringList = false
                                focused = false
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 288)
                sourceLine
            }
        }
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0xf3f3f1)))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
    }
}

private extension AlbumField {
    /// discogs kræver "data provided by discogs" med link lige ved dataene
    @ViewBuilder var sourceLine: some View {
        switch model.albumSource {
        case .discogs(let url)?:
            footer(text: "data provided by discogs", url: url ?? URL(string: "https://www.discogs.com")!)
        case .musicbrainz?:
            footer(text: "data from musicbrainz", url: URL(string: "https://musicbrainz.org")!)
        case nil:
            EmptyView()
        }
    }

    func footer(text: String, url: URL) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack {
                Link(text, destination: url)
                    .font(Theme.font(10))
                    .foregroundColor(Theme.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 22)
        }
    }
}

private struct SuggestionRow: View {
    let album: MBAlbum
    let pick: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Circle().fill(Theme.greenTop).frame(width: 7, height: 7).opacity(hover ? 1 : 0)
                Text(album.title.lowercased())
                    .font(Theme.font(12, hover ? .semibold : .regular))
                    .foregroundColor(hover ? Theme.text : Theme.secondary)
                    .lineLimit(1)
                if !album.kind.isEmpty {
                    Text(album.kind.lowercased()).font(Theme.font(9.5)).foregroundColor(Theme.faint)
                }
                Spacer(minLength: 8)
                Text(album.year).font(Theme.font(11)).foregroundColor(Theme.faint).monospacedDigit()
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - albums

private enum Col {
    static let rank: CGFloat = 22, match: CGFloat = 50, quality: CGFloat = 104, speed: CGFloat = 70, status: CGFloat = 64
}

/// kolonneoverskrift, der kan klikkes for at sortere; den valgte får polyplays grønne streg
private struct SortHeader: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let key: AppModel.SortKey

    var body: some View {
        let on = model.sortKey == key
        Button { model.sortKey = key } label: {
            Text(title)
                .foregroundColor(on ? Theme.text : Theme.secondary)
                .overlay(alignment: .bottomLeading) {
                    Rectangle().fill(Theme.greenTop).frame(height: 2).offset(y: 8).opacity(on ? 1 : 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("sort by " + title)
    }
}

private struct AlbumsSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                SectionTitle(text: "albums").frame(width: 204, alignment: .leading)
                Text(info).font(Theme.font(12)).foregroundColor(Theme.faint).lineLimit(1)
                Spacer(minLength: 12)
                Text("double-click to download").font(Theme.font(11)).foregroundColor(Theme.secondary)
            }
            .padding(.bottom, 14)

            HStack(spacing: 14) {
                Text("#").frame(width: Col.rank, alignment: .leading)
                SortHeader(title: "match", key: .match).frame(width: Col.match, alignment: .leading)
                Text("album").frame(maxWidth: .infinity, alignment: .leading)
                SortHeader(title: "quality", key: .quality).frame(width: Col.quality, alignment: .leading)
                SortHeader(title: "speed", key: .speed).frame(width: Col.speed, alignment: .leading)
                Text("status").frame(width: Col.status, alignment: .leading)
            }
            .font(Theme.font(11, .semibold))
            .foregroundColor(Theme.secondary)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            content
        }
    }

    private var info: String {
        switch model.phase {
        case .done(let sources, let secs): return "\(model.allResults.count) found among \(sources) sources · \(secs) s"
        case .searching(_, let sources): return "searching … \(sources) sources so far"
        default: return ""
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            Message(text: model.engine.status == .online ? "type an artist and press search" : model.engine.status.text)
        case .failed(let why):
            Message(text: why)
        case .searching(let secs, _):
            VStack(alignment: .leading, spacing: 8) {
                ProgressTrack(progress: Double(secs) / Double(AppModel.searchSeconds), fill: AnyShapeStyle(Theme.greenTop))
                    .frame(width: 260)
                Text("collecting answers for \(AppModel.searchSeconds) s – the list comes in one go")
                    .font(Theme.font(11)).foregroundColor(Theme.secondary)
            }
            .padding(.top, 14)
            .padding(.leading, 14)
        case .done(let sources, _):
            if model.results.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Message(text: "no matches among \(sources) sources")
                    if let st = model.lastStats {
                        Text(st.summary).font(Theme.font(11)).foregroundColor(Theme.faint)
                            .padding(.leading, 14).textSelection(.enabled)
                    }
                    Button("show raw answers in finder") { model.showLastSearch() }
                        .buttonStyle(.plain).font(Theme.font(11, .semibold))
                        .padding(.leading, 14)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(Array(model.results.enumerated()), id: \.element.id) { i, m in
                            AlbumRow(rank: i + 1, match: m)
                        }
                        if model.moreCount > 0 {
                            Button { model.loadMore() } label: {
                                HStack(spacing: 8) {
                                    SquareKey(on: false, size: 16)
                                    Text("load more").font(Theme.font(12, .semibold))
                                    Text("\(min(model.moreCount, AppModel.pageSize)) of \(model.moreCount) more")
                                        .font(Theme.font(11)).foregroundColor(Theme.faint)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

private struct Message: View {
    let text: String
    var body: some View {
        Text(text).font(Theme.font(12)).foregroundColor(Theme.secondary)
            .padding(.top, 14).padding(.leading, 14)
            .textSelection(.enabled)
    }
}

private struct AlbumRow: View {
    @EnvironmentObject private var model: AppModel
    let rank: Int
    let match: Match

    private var job: DownloadJob? { model.jobs.last { $0.match.id == match.id } }

    var body: some View {
        HStack(spacing: 14) {
            Text("\(rank)").font(Theme.font(13, .semibold)).foregroundColor(Theme.secondary)
                .frame(width: Col.rank, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { n in LED(on: n <= match.dots, size: 7) }
            }
            .frame(width: Col.match, alignment: .leading)
            .help("match \(match.dots) of 5")

            VStack(alignment: .leading, spacing: 3) {
                Text(match.title.lowercased())
                    .font(Theme.font(13, job == nil ? .medium : .semibold))
                    .lineLimit(1)
                Text(meta).font(Theme.font(10.5)).foregroundColor(Theme.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Text(match.format.lowercased())
                    .font(Theme.font(9.5, .semibold))
                    .foregroundColor(match.format == "MP3" ? Theme.secondary : Color(hex: 0x43553a))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3)
                        .fill(match.format == "MP3" ? Color(hex: 0xd3d4d1) : Color(hex: 0xd6e4cb)))
                Text(match.qualityText.lowercased()).font(Theme.font(11)).foregroundColor(Theme.secondary).lineLimit(1)
            }
            .frame(width: Col.quality, alignment: .leading)

            Text(speedText(Double(match.uploadSpeed))).font(Theme.font(12, .semibold))
                .frame(width: Col.speed, alignment: .leading)
            status.font(Theme.font(11, .semibold))
                .frame(width: Col.status, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 3).fill(job == nil ? Color.white.opacity(0.35) : Theme.field))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(job == nil ? Color(hex: 0xc9cac7) : Color(hex: 0xa6bb93), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.download(match) }
    }

    private var meta: String {
        let tracks = match.isTrack ? "track" : "\(match.trackCount)/\(match.expectedTracks) tracks"
        return "\(tracks) · \(match.totalBytes.sizeText)"
    }

    @ViewBuilder private var status: some View {
        if let job = job {
            switch job.state {
            case .waiting: Text("waiting").foregroundColor(Theme.faint)
            case .active: Text("loading").foregroundColor(Theme.busy)
            case .done: Text("done").foregroundColor(Theme.ok)
            case .failed: Text("failed").foregroundColor(Theme.bad)
            }
        } else if match.freeSlot {
            Text("free").foregroundColor(Theme.ok)
        } else {
            Text("queue \(match.queueLength)").foregroundColor(Color(hex: 0x8a8c89))
        }
    }
}

// MARK: - downloads

private struct DownloadsSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                SectionTitle(text: "downloads").frame(width: 204, alignment: .leading)
                Text(model.settings.downloadDisplay).font(Theme.font(12)).foregroundColor(Theme.faint).lineLimit(1)
                Spacer(minLength: 12)
                right
            }
            .padding(.bottom, 10)

            if model.jobs.isEmpty {
                Text("double-click an album to download it here")
                    .font(Theme.font(11)).foregroundColor(Theme.faint)
                    .frame(height: 26)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.jobs) { job in DownloadRow(job: job) }
                    }
                }
                .frame(height: 26 * 4)
            }
        }
    }

    @ViewBuilder private var right: some View {
        if case .failed(let why) = model.engine.status {
            HStack(spacing: 10) {
                Text(why).font(Theme.font(11)).foregroundColor(Theme.bad).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 360, alignment: .trailing)
                Button("log") { model.engine.openLog() }.buttonStyle(.plain).font(Theme.font(11, .semibold))
                Button("settings") { model.showSettings = true }.buttonStyle(.plain).font(Theme.font(11, .semibold))
            }
        } else if model.engine.status != .online {
            Text(model.engine.status.text).font(Theme.font(11)).foregroundColor(Theme.secondary)
        } else {
            HStack(spacing: 12) {
                let active = model.jobs.filter { $0.state == .active }.count
                Text("\(active) of \(AppModel.maxParallel) running").font(Theme.font(11)).foregroundColor(Theme.secondary)
                if model.jobs.contains(where: { $0.state == .done }) {
                    Button("clear") { model.clearFinished() }.buttonStyle(.plain).font(Theme.font(11, .semibold))
                }
            }
        }
    }
}

private struct DownloadRow: View {
    @EnvironmentObject private var model: AppModel
    let job: DownloadJob

    var body: some View {
        HStack(spacing: 16) {
            Text(job.match.title.lowercased()).font(Theme.font(12, .medium)).lineLimit(1)
                .frame(width: 280, alignment: .leading)
            ProgressTrack(progress: job.state == .done ? 1 : job.progress, fill: fill)
            Text(info).font(Theme.font(11)).foregroundColor(infoColor).lineLimit(1).monospacedDigit()
                .frame(width: 220, alignment: .trailing)
            Button { model.stop(job) } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.secondary)
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(job.state == .done ? "remove from list (files stay)" : "stop and delete")
        }
        .frame(height: 26)
    }

    private var fill: AnyShapeStyle {
        switch job.state {
        case .active: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xffc85a), Color(hex: 0xe09a2a)], startPoint: .top, endPoint: .bottom))
        case .done: return AnyShapeStyle(Theme.greenTop)
        case .failed: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xe06a52), Color(hex: 0xc4452f)], startPoint: .top, endPoint: .bottom))
        case .waiting: return AnyShapeStyle(Color(hex: 0xa9aba8))
        }
    }

    private var info: String {
        switch job.state {
        case .waiting: return "waiting for a free slot"
        case .active:
            let pct = Int((job.progress * 100).rounded())
            let s = job.speed > 0 ? " · " + speedText(job.speed) : ""
            return "\(pct) % · \(job.doneFiles) of \(job.totalFiles) files\(s)"
        case .done: return "done · \(job.match.totalBytes.sizeText)"
        case .failed(let why): return "failed · " + why
        }
    }

    private var infoColor: Color {
        switch job.state {
        case .done: return Theme.ok
        case .failed: return Theme.bad
        case .waiting: return Theme.faint
        case .active: return Theme.secondary
        }
    }
}

/// tynd forsænket proceslinje
struct ProgressTrack: View {
    var progress: Double
    var fill: AnyShapeStyle

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0xcfd0cb))
                    .overlay(Capsule().stroke(Color.black.opacity(0.12), lineWidth: 0.5))
                Capsule().fill(fill)
                    .frame(width: max(4, g.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: 6)
        .background(Capsule().fill(Color.white).offset(y: 1))
        .animation(.easeOut(duration: 0.3), value: progress)
    }
}

// MARK: - settings

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var username = Keychain.load()?.username ?? ""
    @State private var password = Keychain.load()?.password ?? ""
    @State private var port = ""
    @State private var downloadFolder = AppSettings.defaultDownloads
    @State private var shareEnabled = false
    @State private var shareFolder: URL?
    @State private var discogsToken = Discogs.token ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("settings").font(Theme.font(28, .medium))
            Text("poly seek · \(model.engine.status.text)").font(Theme.font(12)).foregroundColor(Theme.secondary).padding(.top, 3)
            HLine().padding(.top, 16)

            SectionTitle(text: "connection").padding(.top, 16)
            HStack(alignment: .top, spacing: 12) {
                labeled("soulseek user") { boxed(NoAutofillField(text: $username, secure: false)) }
                labeled("password") { boxed(NoAutofillField(text: $password, secure: true)) }
                labeled("port") {
                    boxed(HStack(spacing: 4) {
                        TextField("", text: $port).textFieldStyle(.plain).font(Theme.font(13))
                        PortBadge(status: String(model.settings.port) == port ? model.portStatus : .unknown,
                                  detail: model.portDetail)
                    })
                }
                .frame(width: 104)
            }
            .padding(.top, 12)
            note(portNote)

            HLine().padding(.top, 16)
            SectionTitle(text: "album list").padding(.top, 16)
            labeled("discogs token (optional)") { plainField(TextField("", text: $discogsToken)) }
                .padding(.top, 12)
            note("with a free token from discogs.com › settings › developers the album list comes from discogs (more eps, 12\"s and white labels). without one, musicbrainz is used. poly seek uses discogs' api but is not affiliated with, sponsored or endorsed by discogs.")

            HLine().padding(.top, 16)
            SectionTitle(text: "download to").padding(.top, 16)
            HStack(spacing: 12) {
                pathBox(AppSettings.short(downloadFolder))
                Button("choose folder …") { if let u = chooseFolder() { downloadFolder = u } }
            }
            .padding(.top, 12)
            note("each album gets its own folder here.")

            HLine().padding(.top, 16)
            SectionTitle(text: "sharing").padding(.top, 16)
            Button { shareEnabled.toggle() } label: {
                HStack(spacing: 10) {
                    SquareKey(on: shareEnabled)
                    Text("share a folder").font(Theme.font(12))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            HStack(spacing: 12) {
                pathBox(shareFolder.map(AppSettings.short) ?? "no folder chosen")
                Button("choose folder …") { if let u = chooseFolder() { shareFolder = u } }
            }
            .padding(.top, 10)
            .opacity(shareEnabled ? 1 : 0.4)
            .disabled(!shareEnabled)
            note("optional. some sources give faster access to users who share.")

            HStack(spacing: 12) {
                Spacer()
                if Keychain.load() != nil {
                    Button("cancel") { model.showSettings = false }
                        .buttonStyle(PolyButtonStyle(lit: false))
                        .keyboardShortcut(.cancelAction)
                }
                Button("save and reconnect") {
                    var s = model.settings
                    s.port = Int(port) ?? 50300
                    s.downloadFolder = downloadFolder
                    s.shareEnabled = shareEnabled && shareFolder != nil
                    s.shareFolder = shareFolder
                    Task { await model.apply(username: username, password: password, settings: s, discogsToken: discogsToken) }
                }
                .buttonStyle(PolyButtonStyle(lit: true))
                .keyboardShortcut(.defaultAction)
                .disabled(username.isEmpty || password.isEmpty)
            }
            .padding(.top, 22)
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.front)
        .foregroundColor(Theme.text)
        .preferredColorScheme(.light)
        .onAppear {
            let s = model.settings
            port = String(s.port)
            if model.portStatus == .unknown || model.portStatus == .failed { model.checkPort() }
            downloadFolder = s.downloadFolder
            shareEnabled = s.shareEnabled
            shareFolder = s.shareFolder
        }
    }

    private func labeled<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            c()
            Text(title).font(Theme.font(11)).padding(.leading, 11)
        }
    }

    private func plainField<F: View>(_ f: F) -> some View {
        f.textFieldStyle(.plain)
            .font(Theme.font(13))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
    }

    private var portNote: String {
        let base = "open the same tcp port in your router for the best connections. close soulseekqt while poly seek runs."
        guard String(model.settings.port) == port else { return base + " the port is tested after save." }
        switch model.portStatus {
        case .open: return "port open – other users can connect to you. close soulseekqt while poly seek runs."
        case .closed: return "port closed – forward tcp \(port) in your router to this mac. downloads still work, just slower and from fewer sources."
        case .checking: return "testing the port …"
        case .failed: return base + " (unclear answer from the soulseek port test – hover the ? to see it.)"
        case .unknown: return base
        }
    }

    private func boxed<F: View>(_ f: F) -> some View {
        f.padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
    }

    private func pathBox(_ text: String) -> some View {
        Text(text).font(Theme.font(12)).lineLimit(1).truncationMode(.middle)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Theme.font(11)).foregroundColor(Theme.secondary).padding(.top, 8)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFolder() -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
}


// MARK: - knap i polyplay-stil: lys plasttast, eller grøn tast der lyser indefra

struct PolyButtonStyle: ButtonStyle {
    var lit: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let on = lit && enabled
        return configuration.label
            .font(Theme.font(12, .semibold))
            .foregroundColor(on ? Color(hex: 0x173010) : Theme.text)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(on ? AnyShapeStyle(KeyPaint.green(radius: 70)) : AnyShapeStyle(KeyPaint.off))
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1)
                        RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(on ? 0.22 : 0.3))
                            .frame(height: 8).padding(.horizontal, 3).padding(.top, 1.5)
                        Spacer(minLength: 0)
                        Rectangle().fill(Color.black.opacity(0.25)).frame(height: 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 2))
            )
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x1f201f)))
            .shadow(color: on ? Color(hex: 0x8fe04a).opacity(0.6) : .clear, radius: on ? 6 : 0)
            .opacity(enabled ? 1 : 0.45)
            .offset(y: configuration.isPressed ? 1 : 0)
    }
}

// MARK: - tekstfelt uden macOS' adgangskode-popup

/// Et NSSecureTextField (og felter ved siden af) får macOS til at vise nøgleringens login-forslag – på Monterey
/// kan det ikke slås fra. Derfor er adgangskoden et almindeligt tekstfelt, der selv viser prikker.
struct NoAutofillField: NSViewRepresentable {
    @Binding var text: String
    var secure: Bool

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 13)
        f.textColor = NSColor(Theme.text)
        f.isAutomaticTextCompletionEnabled = false
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        f.delegate = context.coordinator
        f.stringValue = secure ? Coordinator.dots(text.count) : text
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.text = $text
        let shown = secure ? Coordinator.dots(text.count) : text
        if f.stringValue != shown && f.currentEditor() == nil { f.stringValue = shown }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, secure: secure) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        static let dot: Character = "•"
        static func dots(_ n: Int) -> String { String(repeating: dot, count: n) }

        var text: Binding<String>
        let secure: Bool
        init(text: Binding<String>, secure: Bool) { self.text = text; self.secure = secure }

        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField else { return }
            guard secure else { text.wrappedValue = f.stringValue; return }

            // feltet viser prikker for de gamle tegn + det nye, man har skrevet/indsat
            let old = Array(text.wrappedValue)
            let shown = Array(f.stringValue)
            var p = 0                                   // uændrede prikker forrest
            while p < shown.count && p < old.count && shown[p] == Self.dot { p += 1 }
            var s = 0                                   // uændrede prikker bagerst
            while s < old.count - p && s < shown.count - p && shown[shown.count - 1 - s] == Self.dot { s += 1 }
            let inserted = shown[p..<(shown.count - s)].filter { $0 != Self.dot }
            let real = String(old[0..<p]) + String(inserted) + String(old[(old.count - s)...])
            text.wrappedValue = real

            // vis kun prikker, og sæt markøren efter det indskrevne
            let caret = p + inserted.count
            f.stringValue = Self.dots(real.count)
            f.currentEditor()?.selectedRange = NSRange(location: caret, length: 0)
        }
    }
}

/// lille mærke til højre i port-feltet: grønt flueben (åben), rødt kryds (lukket), snurrer (tester)
private struct PortBadge: View {
    let status: AppModel.PortStatus
    var detail: String = ""
    var body: some View {
        Group {
            switch status {
            case .open:
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: 0x4f9a2c))
                    .help("port open")
            case .closed:
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.bad)
                    .help("port closed")
            case .checking:
                ProgressView().controlSize(.mini)
            case .failed:
                Text("?").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: 0xa86a10))
                    .help(detail.isEmpty ? "the port test could not be reached" : detail)
            case .unknown:
                EmptyView()
            }
        }
        .frame(width: 14)
    }
}


// MARK: - huskeliste

private struct WishlistPanel: View {
    @EnvironmentObject private var model: AppModel
    @State private var newText = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(text: "list")
                Text(model.wishlist.isEmpty ? "" : "\(model.wishlist.count)")
                    .font(Theme.font(12)).foregroundColor(Theme.faint)
                Spacer()
                Text("double-click to search").font(Theme.font(11)).foregroundColor(Theme.secondary)
                Button { model.showWishlist = false } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(Theme.secondary)
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
            }

            // skriv selv: "kunstner – album"
            HStack(spacing: 10) {
                TextField("artist – album", text: $newText)
                    .focused($focused)
                    .textFieldStyle(.plain)
                    .font(Theme.font(13))
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Theme.field))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.line, lineWidth: 1))
                    .onSubmit(add)
                Button(action: add) { SquareKey(on: !newText.isEmpty) }
                    .buttonStyle(.plain)
                    .help("add to list")
                    .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 12)

            HLine().padding(.top, 12)

            if model.wishlist.isEmpty {
                Text("nothing yet – type above, or use + list on discogs")
                    .font(Theme.font(11)).foregroundColor(Theme.faint)
                    .padding(.vertical, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.wishlist) { item in WishRow(item: item) }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 340)
            }
        }
        .padding(18)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.front))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 8)
        .onAppear { focused = true; model.fillMissingCovers() }
        .onExitCommand { model.showWishlist = false }
    }

    private func add() {
        model.addWish(text: newText)
        newText = ""
    }
}

private struct WishRow: View {
    @EnvironmentObject private var model: AppModel
    let item: WishItem
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            WishCover(url: item.cover.flatMap(URL.init(string:)))
            Text(item.display.lowercased())
                .font(Theme.font(12, hover ? .semibold : .regular))
                .foregroundColor(hover ? Theme.text : Theme.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if item.fromDiscogs {
                Text("discogs").font(Theme.font(9.5)).foregroundColor(Theme.faint)
            }
            Text(Self.date.string(from: item.added)).font(Theme.font(10.5)).foregroundColor(Theme.faint).monospacedDigit()
            Button { model.removeWish(item) } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(Theme.secondary)
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hover ? 1 : 0.35)
            .help("remove from list")
        }
        .frame(height: 26)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { model.searchWish(item) }
    }

    private static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d/M"
        return f
    }()
}

/// mini-forside, kun lidt højere end teksten
private struct WishCover: View {
    let url: URL?
    private let size: CGFloat = 22
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2).fill(Theme.line.opacity(0.45))
            if let img = image {
                Image(nsImage: img).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black.opacity(0.12), lineWidth: 0.5))
        .task(id: url) { image = await CoverCache.image(for: url) }
    }
}
