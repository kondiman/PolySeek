import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            SearchPanel()
                .zIndex(10)                 // albumlisten skal ligge over resultaterne
            Rectangle().fill(Theme.line).frame(height: 1)
            ResultsArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DownloadsPanel()
        }
        .background(Theme.window)
        .foregroundColor(Theme.ink)
        .preferredColorScheme(.light)
        .sheet(isPresented: $model.showLogin) { LoginView() }
        .task { await model.boot() }
    }
}

// MARK: - Søgepanel

struct SearchPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            Field(label: "Kunstner", text: $model.artist)
                .frame(minWidth: 150)
            AlbumField()
                .frame(minWidth: 170)
            Field(label: "Track", text: $model.track, placeholder: "Valgfrit")
                .frame(minWidth: 120)
            FormatToggles()
            BitrateKnob()
            Button {
                Task { await model.search() }
            } label: {
                Label("Søg", systemImage: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.green)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canSearch)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Theme.panel)
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var placeholder = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
            InputBox(text: $text, placeholder: placeholder)
        }
    }
}

struct InputBox: View {
    @Binding var text: String
    var placeholder = ""
    var focus: FocusState<Bool>.Binding? = nil

    var body: some View {
        Group {
            if let focus = focus {
                TextField(placeholder, text: $text).focused(focus)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: 14, weight: .medium))
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(white: 0.8), lineWidth: 1))
    }
}

/// Albumfeltet med rullelisten over kunstnerens udgivelser.
struct AlbumField: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var focused: Bool
    @State private var hoveringList = false

    private var filtered: [MBAlbum] {
        let q = Ranking.normalize(model.album).trimmingCharacters(in: .whitespaces)
        let list = model.albumSuggestions
        if q.isEmpty || list.contains(where: { $0.title == model.album }) { return list }
        return list.filter { Ranking.normalize($0.title).contains(q) }
    }

    private var showList: Bool { (focused || hoveringList) && (!filtered.isEmpty || model.loadingAlbums) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Album").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
                if model.loadingAlbums { ProgressView().controlSize(.mini) }
            }
            InputBox(text: $model.album, placeholder: model.albumSuggestions.isEmpty ? "" : "Vælg eller skriv",
                     focus: $focused)
        }
        .overlay(alignment: .topLeading) {
            if showList {
                suggestionList
                    .offset(y: 62)
                    .onHover { hoveringList = $0 }
            }
        }
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if filtered.isEmpty {
                Text("Henter udgivelser …").font(.system(size: 12)).foregroundColor(Theme.muted).padding(12)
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
                    .padding(4)
                }
                .frame(maxHeight: 300)
            }
        }
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(red: 0.976, green: 0.976, blue: 0.969)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(white: 0.78), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}

struct SuggestionRow: View {
    let album: MBAlbum
    let pick: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Text(album.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !album.kind.isEmpty {
                    Text(album.kind).font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(hover ? Color.white.opacity(0.25) : Theme.bar))
                }
                Spacer(minLength: 8)
                Text(album.year).font(.system(size: 12)).monospacedDigit()
                    .foregroundColor(hover ? .white : Theme.muted)
            }
            .foregroundColor(hover ? .white : Theme.ink)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Theme.green : Color.clear))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct FormatToggles: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Format").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
            HStack(spacing: 3) {
                ForEach(AudioFormat.allCases) { f in
                    let on = model.formats.contains(f)
                    Button {
                        var next = model.formats
                        if on { next.remove(f) } else { next.insert(f) }
                        if !next.isEmpty { model.formats = next }
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .foregroundColor(on ? .white : Color(white: 0.29))
                            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.green : Color.clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.line))
        }
    }
}

/// Mat grå drejeknap: klik skifter mellem 160, 192 og 320 kbps (kun MP3).
struct BitrateKnob: View {
    @EnvironmentObject private var model: AppModel
    private let steps = [160, 192, 320]

    var body: some View {
        let mp3 = model.formats.contains(.mp3)
        let angle: Double = model.minKbps == 160 ? -60 : (model.minKbps == 192 ? 0 : 60)
        HStack(spacing: 10) {
            Button {
                let i = steps.firstIndex(of: model.minKbps) ?? 2
                model.minKbps = steps[(i + 1) % steps.count]
            } label: {
                ZStack {
                    Circle().fill(Theme.knob)
                    Circle().stroke(Color(white: 0.52), lineWidth: 1)
                    Capsule().fill(Color(white: 0.96)).frame(width: 3, height: 12)
                        .offset(y: -11)
                        .rotationEffect(.degrees(angle))
                }
                .frame(width: 40, height: 40)
                .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                .animation(.easeOut(duration: 0.15), value: model.minKbps)
            }
            .buttonStyle(.plain)
            .help("Mindste MP3-bitrate")
            VStack(alignment: .leading, spacing: 1) {
                Text("MP3 mindst").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
                Text("\(model.minKbps) kbps").font(.system(size: 14, weight: .semibold))
                Text("160 · 192 · 320").font(.system(size: 10)).foregroundColor(Theme.muted)
            }
        }
        .opacity(mp3 ? 1 : 0.35)
        .disabled(!mp3)
    }
}

// MARK: - Resultater

struct ResultsArea: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        switch model.phase {
        case .idle:
            Placeholder(text: model.engine.status == .online
                        ? "Skriv kunstner og album, og tryk Søg."
                        : model.engine.status.text)
        case .searching(let secs, let sources):
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Theme.line, lineWidth: 6)
                    Circle().trim(from: 0, to: CGFloat(secs) / CGFloat(AppModel.searchSeconds))
                        .stroke(Theme.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: secs)
                    Text("\(max(0, AppModel.searchSeconds - secs))")
                        .font(.system(size: 22, weight: .semibold)).monospacedDigit()
                }
                .frame(width: 70, height: 70)
                Text("Samler svar … \(sources) kilder indtil videre")
                    .font(.system(size: 14)).foregroundColor(Theme.muted)
                Text("Listen vises samlet, når søgningen er færdig")
                    .font(.system(size: 12)).foregroundColor(Theme.muted.opacity(0.8))
            }
        case .failed(let why):
            Placeholder(text: why)
        case .done(let sources, let secs):
            if model.results.isEmpty {
                Placeholder(text: "Ingen match i de valgte formater blandt \(sources) kilder.")
            } else {
                ResultList(sources: sources, seconds: secs)
            }
        }
    }
}

struct Placeholder: View {
    let text: String
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().stroke(Color(white: 0.6), lineWidth: 5).frame(width: 46, height: 46)
                Circle().fill(Theme.green).frame(width: 16, height: 16)
            }
            Text(text).font(.system(size: 14)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
        }
        .padding(30)
    }
}

struct ResultList: View {
    @EnvironmentObject private var model: AppModel
    let sources: Int
    let seconds: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("\(model.results.count) bedste match").font(.system(size: 20, weight: .semibold))
                Text("Samlet i \(seconds) sek. fra \(sources) kilder · sorteret efter kvalitet, fuldstændighed og hastighed")
                    .font(.system(size: 12)).foregroundColor(Theme.muted).lineLimit(1)
                Spacer()
                Text("Dobbeltklik for at hente").font(.system(size: 12)).foregroundColor(Theme.muted)
            }
            .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 8)

            HStack(spacing: 14) {
                Text("#").frame(width: 24, alignment: .leading)
                Text("Match").frame(width: 66, alignment: .leading)
                Text("Album").frame(maxWidth: .infinity, alignment: .leading)
                Text("Hastighed").frame(width: 90, alignment: .leading)
                Text("Status").frame(width: 90, alignment: .leading)
            }
            .font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.muted)
            .padding(.horizontal, 38).padding(.bottom, 6)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { i, m in
                        ResultRow(rank: i + 1, match: m)
                    }
                }
                .padding(.horizontal, 22).padding(.bottom, 14)
            }
        }
    }
}

struct ResultRow: View {
    @EnvironmentObject private var model: AppModel
    let rank: Int
    let match: Match
    @State private var hover = false

    private var job: DownloadJob? {
        model.jobs.last { $0.match.id == match.id }
    }

    var body: some View {
        HStack(spacing: 14) {
            Text("\(rank)").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.muted)
                .frame(width: 24, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { n in
                    Circle().fill(n <= match.dots ? Theme.green : Theme.line).frame(width: 9, height: 9)
                }
            }
            .frame(width: 66, alignment: .leading)
            .help("Match \(match.dots) af 5")

            VStack(alignment: .leading, spacing: 3) {
                Text(match.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                HStack(spacing: 8) {
                    Text(match.format)
                        .font(.system(size: 10, weight: .bold)).foregroundColor(Theme.greenInk)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.greenBg))
                    Text(meta).font(.system(size: 12)).foregroundColor(Theme.muted).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(speedText(Double(match.uploadSpeed))).font(.system(size: 13, weight: .semibold))
                .frame(width: 90, alignment: .leading)
            statusView.frame(width: 90, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .frame(height: 60)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.white : (rank == 1 ? Color.white : Theme.row)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(rank == 1 || hover ? Color(red: 0.66, green: 0.78, blue: 0.69) : Color(white: 0.88), lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { model.download(match) }
    }

    private var meta: String {
        let tracks = match.isTrack ? "Nummer" : "\(match.trackCount)/\(match.expectedTracks) numre"
        return "\(tracks) · \(match.qualityText) · \(match.totalBytes.sizeText)"
    }

    @ViewBuilder private var statusView: some View {
        if let job = job {
            switch job.state {
            case .waiting: Text("Venter").foregroundColor(Theme.muted)
            case .active: Text("Henter").foregroundColor(Theme.greenInk)
            case .done: Label("Hentet", systemImage: "checkmark").foregroundColor(Theme.greenInk)
            case .failed: Text("Fejl").foregroundColor(Theme.red)
            }
        } else if match.freeSlot {
            Text("Ledig nu").foregroundColor(Theme.greenInk)
        } else {
            Text("Kø: \(match.queueLength)").foregroundColor(Theme.amber)
        }
    }
}

// MARK: - Hentninger

struct DownloadsPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                    Text(model.engine.status.text).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.muted)
                        .lineLimit(2).textSelection(.enabled)
                    if case .failed = model.engine.status {
                        Button("Vis log") { model.engine.openLog() }.controlSize(.small)
                        Button("Log ind …") { model.showLogin = true }.controlSize(.small)
                    }
                    Spacer()
                    if !model.jobs.isEmpty {
                        let active = model.jobs.filter { $0.state == .active }.count
                        Text("Henter til Skrivebordet · \(active) af \(AppModel.maxParallel) pladser i brug")
                            .font(.system(size: 12)).foregroundColor(Theme.muted)
                        if model.jobs.contains(where: { $0.state == .done }) {
                            Button("Ryd færdige") { model.clearFinished() }.controlSize(.small)
                        }
                    }
                }
                ForEach(model.jobs) { job in
                    DownloadRow(job: job)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(Theme.bar)
        }
    }

    private var statusColor: Color {
        switch model.engine.status {
        case .online: return Theme.green
        case .failed: return Theme.red
        default: return Color(white: 0.6)
        }
    }
}

struct DownloadRow: View {
    @EnvironmentObject private var model: AppModel
    let job: DownloadJob

    var body: some View {
        HStack(spacing: 14) {
            Text(job.match.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                .frame(width: 280, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.82))
                GeometryReader { g in
                    Capsule().fill(barColor).frame(width: max(8, g.size.width * job.progress))
                }
            }
            .frame(height: 8)
            Text(detail).font(.system(size: 12)).foregroundColor(Theme.muted).monospacedDigit()
                .frame(width: 170, alignment: .trailing)
            Button {
                model.stop(job)
            } label: {
                Image(systemName: job.state == .done ? "xmark" : "stop.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(job.state == .done ? Theme.muted : Color(white: 0.45))
            }
            .buttonStyle(.plain)
            .help(job.state == .done ? "Fjern fra listen (filerne bliver liggende)" : "Stop og fjern fra Skrivebordet")
        }
        .frame(height: 22)
    }

    private var barColor: Color {
        if case .failed = job.state { return Theme.red }
        return Theme.green
    }

    private var detail: String {
        switch job.state {
        case .waiting: return "Venter på ledig plads"
        case .active:
            let s = job.speed > 0 ? " · " + speedText(job.speed) : ""
            return "\(job.doneFiles) af \(job.totalFiles) filer\(s)"
        case .done: return "Færdig · \(job.match.totalBytes.sizeText)"
        case .failed(let why): return why
        }
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @State private var username = Keychain.load()?.username ?? ""
    @State private var password = Keychain.load()?.password ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Soulseek-konto").font(.system(size: 20, weight: .semibold))
            Text("Brug dit eksisterende brugernavn. Findes navnet ikke, oprettes det automatisk første gang. Luk SoulseekQt, mens PolySeek kører – samme konto kan kun være logget ind ét sted.")
                .font(.system(size: 12)).foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Brugernavn").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
                TextField("", text: $username).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Adgangskode").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
                SecureField("", text: $password).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                if Keychain.load() != nil {
                    Button("Annullér") { model.showLogin = false }
                }
                Button("Gem og forbind") {
                    Task { await model.saveLogin(username: username, password: password) }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.green)
                .keyboardShortcut(.defaultAction)
                .disabled(username.isEmpty || password.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
