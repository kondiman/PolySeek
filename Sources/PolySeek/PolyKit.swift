import SwiftUI
import AppKit
import AVFoundation

// Byggeklodser kopieret fra PolyPlay (Theme.swift, Components.swift, KeyClick.swift),
// så PolySeek ser og føles præcis ens.

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: opacity)
    }
}

enum Theme {
    static let text = Color(hex: 0x222321)
    static let secondary = Color(hex: 0x4d4f4c)
    static let faint = Color(hex: 0x9a9c99)
    static let line = Color(hex: 0xb9bbb8)
    static let lineHi = Color.white
    static let front = LinearGradient(colors: [Color(hex: 0xecedec), Color(hex: 0xdbdcda)],
                                      startPoint: .top, endPoint: .bottom)
    static let greenTop = LinearGradient(colors: [Color(hex: 0xa6bb93), Color(hex: 0x84a072)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    static let bezel = LinearGradient(colors: [Color(hex: 0x9a9c99), .white],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let field = Color(hex: 0xf6f6f4)

    // led-farver som i polyplays display
    static let ledGreen = Color(hex: 0x9dff2e)
    static let ledOff = Color(hex: 0xb3b4b1)

    // status
    static let ok = Color(hex: 0x4f7a3a)
    static let busy = Color(hex: 0xa86a10)
    static let bad = Color(hex: 0xb13a22)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - linjer (1 px grå med 1 px hvid under / til højre)

struct HLine: View {
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            Rectangle().fill(Theme.lineHi).frame(height: 1)
        }
    }
}

struct SectionTitle: View {
    var text: String
    var body: some View {
        Text(text).font(Theme.font(15, .semibold)).foregroundColor(Theme.text).fixedSize()
    }
}

// MARK: - lufthuller

struct Vents: View {
    var columns = 58
    var rows = 6
    var body: some View {
        Canvas { ctx, _ in
            for r in 0..<rows {
                for c in 0..<columns {
                    let x = 2.5 + CGFloat(c) * 8
                    let y = 2.5 + CGFloat(r) * 7.5
                    func dot(_ dx: CGFloat, _ dy: CGFloat, _ rad: CGFloat, _ color: Color) {
                        ctx.fill(Path(ellipseIn: CGRect(x: x + dx - rad, y: y + dy - rad, width: rad * 2, height: rad * 2)),
                                 with: .color(color))
                    }
                    dot(0, 0.8, 2.1, .white)
                    dot(0, 0, 2.1, Color(hex: 0x454745))
                    dot(0, -0.35, 1.5, Color(hex: 0x232423))
                }
            }
        }
        .frame(width: CGFloat(columns - 1) * 8 + 5, height: CGFloat(rows - 1) * 7.5 + 6)
        .accessibilityHidden(true)
    }
}

// MARK: - kontrollampe

struct Lamp: View {
    var on: Bool = true
    var body: some View {
        ZStack {
            Circle().fill(Theme.bezel).frame(width: 14, height: 14)
            Circle().fill(on ? Color(hex: 0x8fd16a) : Color(hex: 0x6b6d6a)).frame(width: 10, height: 10)
            if on {
                Circle().fill(Color(hex: 0x8fd16a).opacity(0.25)).frame(width: 18, height: 18).blur(radius: 1.6)
            }
            Circle().fill(Color.white.opacity(0.7)).frame(width: 3.2, height: 3.2).offset(x: -1.5, y: -1.5)
        }
        .frame(width: 18, height: 18)
    }
}

// MARK: - tastefyld (slukket hvid plast / lyser grønt indefra)

enum KeyPaint {
    static let off = LinearGradient(stops: [.init(color: Color(hex: 0xecedea), location: 0),
                                            .init(color: Color(hex: 0xdfe0dc), location: 0.5),
                                            .init(color: Color(hex: 0xcfd0cb), location: 1)],
                                    startPoint: .top, endPoint: .bottom)
    /// grøn med "brændt" lyskegle i midten: næsten hvid inderst, mættet grøn ud mod kanten
    static func green(radius: CGFloat) -> RadialGradient {
        RadialGradient(stops: [.init(color: Color(hex: 0xffffff), location: 0),
                               .init(color: Color(hex: 0xf1ffd6), location: 0.22),
                               .init(color: Color(hex: 0xa8e86a), location: 0.5),
                               .init(color: Color(hex: 0x4f9a2c), location: 1)],
                       center: UnitPoint(x: 0.5, y: 0.47), startRadius: 0, endRadius: radius)
    }
}

// MARK: - tastebank (55 × 51, 3 px mellemrum, sort ramme i en brønd)

enum KeyBankMetrics {
    static let capW: CGFloat = 55
    static let capH: CGFloat = 51
    static let gap: CGFloat = 3
    /// samlet højde inkl. ramme og brønd
    static let height: CGFloat = capH + 2 * gap + 4
}

struct KeyBankFrame<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: KeyBankMetrics.gap) { content }
            .padding(KeyBankMetrics.gap)
            .background(RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x1f201f)))
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.line))
            .background(RoundedRectangle(cornerRadius: 3).stroke(Color.white, lineWidth: 1).offset(y: 1))
    }
}

/// én tast som i polyplays transport: tekst eller sf-symbol præcis i midten
struct ConsoleKey: View {
    enum Legend { case text(String), symbol(String) }
    var legend: Legend
    var lit: Bool
    var accessibility: String
    var action: () -> Void

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(ConsoleKeyStyle(legend: legend, lit: lit))
            .accessibilityLabel(accessibility)
            .accessibilityValue(lit ? "on" : "off")
    }
}

private struct ConsoleKeyStyle: ButtonStyle {
    var legend: ConsoleKey.Legend
    var lit: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return ZStack {
            RoundedRectangle(cornerRadius: 1.5).fill(lit ? AnyShapeStyle(KeyPaint.green(radius: 34)) : AnyShapeStyle(KeyPaint.off))
            if pressed && !lit {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.black.opacity(0.08))
            }
            // hård plast: skarp lys kant foroven, mørk forneden, svag glans
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(pressed ? 0.5 : 0.85)).frame(height: 1.2)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(lit ? 0.22 : 0.3))
                    .frame(height: KeyBankMetrics.capH * 0.28)
                    .padding(.horizontal, 3)
                    .padding(.top, 2)
                Spacer(minLength: 0)
                Rectangle().fill(Color.black.opacity(0.25)).frame(height: 1.2)
            }
            Group {
                switch legend {
                case .text(let s):
                    Text(s).font(.system(size: 12.5, weight: .bold))
                case .symbol(let name):
                    Image(systemName: name).font(.system(size: 15.5, weight: .bold))
                }
            }
            .foregroundColor(lit ? Color(hex: 0x173010) : Color(hex: 0x3a3c3b))
        }
        .frame(width: KeyBankMetrics.capW, height: KeyBankMetrics.capH)
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
        .shadow(color: lit ? Color(hex: 0x8fe04a).opacity(0.65) : .clear, radius: lit ? 6 : 0)
        .offset(y: pressed ? 1 : 0)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.08), value: pressed)
        .onChange(of: pressed) { down in if down { MainActor.assumeIsolated { KeyClick.play() } } }
    }
}

// MARK: - lille firkantet tast (som stream-tasterne)

struct SquareKey: View {
    var on: Bool = false
    var size: CGFloat = 22

    var body: some View {
        let frame: CGFloat = size + 2.8
        return ZStack {
            RoundedRectangle(cornerRadius: 1.8).fill(Color.white.opacity(0.8))
                .frame(width: frame, height: frame).offset(y: 0.8)
            RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: 0x1f201f))
                .frame(width: frame, height: frame)
            ZStack {
                if on {
                    RoundedRectangle(cornerRadius: 1).fill(KeyPaint.green(radius: size * 0.75))
                } else {
                    RoundedRectangle(cornerRadius: 1).fill(KeyPaint.off)
                }
                VStack(spacing: 0) {
                    Rectangle().fill(Color.white.opacity(0.9)).frame(height: 0.9)
                    RoundedRectangle(cornerRadius: 0.6)
                        .fill(Color.white.opacity(0.25))
                        .frame(height: size * 0.3)
                        .padding(.horizontal, 2)
                        .padding(.top, 1.1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Color.black.opacity(0.25)).frame(height: 0.9)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 1))
            .shadow(color: on ? Color(hex: 0xa9e07f).opacity(0.5) : .clear, radius: on ? 4 : 0)
        }
        .frame(width: frame + 1, height: frame + 1)
    }
}

// MARK: - lille lysdiode

struct LED: View {
    var on: Bool
    var size: CGFloat = 6
    var body: some View {
        Circle()
            .fill(on ? Theme.ledGreen : Theme.ledOff)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Color.black.opacity(on ? 0 : 0.15), lineWidth: 0.5))
            .shadow(color: on ? Theme.ledGreen.opacity(0.9) : .clear, radius: on ? 2.5 : 0)
    }
}

// MARK: - tasteklik (syntetiseret, ingen lydfil)

@MainActor
enum KeyClick {
    private static var player: AVAudioPlayer? = {
        let sr = 44100.0, n = Int(sr * 0.005), k = 700.0
        var buf = [Double](repeating: 0, count: n)
        var seed: UInt32 = 12345
        var lp = 0.0, phase = 0.0, peak = 1e-9
        for i in 0..<n {
            seed = seed &* 1664525 &+ 1013904223
            let noise = Double(Int32(bitPattern: seed)) / Double(Int32.max)
            lp += (noise - lp) * 0.08
            let t = Double(i) / sr
            let f = 45 + (160 - 45) * exp(-t * k * 2.5)
            phase += 2 * .pi * f / sr
            let x = Double(i) / Double(n)
            let tail = x < 0.4 ? 1 : pow(cos((x - 0.4) / 0.6 * .pi / 2), 2)
            let env = min(1, t / 0.0004) * exp(-t * k) * tail
            buf[i] = sin(phase) * env + lp * exp(-t * k * 3) * 0.08
            peak = max(peak, abs(buf[i]))
        }
        let pcm = buf.map { Int16($0 / peak * 0.8 * 32767) } + [Int16](repeating: 0, count: 600)
        let total = pcm.count
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + total * 2)); d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(UInt32(sr)); u32(UInt32(sr) * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(total * 2))
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        let p = try? AVAudioPlayer(data: d)
        p?.volume = 0.0375
        p?.prepareToPlay()
        return p
    }()

    static func play() {
        guard UserDefaults.standard.object(forKey: "keyClicks") == nil || UserDefaults.standard.bool(forKey: "keyClicks") else { return }
        player?.currentTime = 0
        player?.play()
    }
}

// MARK: - dock-ikonet: grønt når klar, blinker rav (hårdt, hvert 0,8 s) mens der hentes

@MainActor
enum DockIcon {
    private static func img(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    }
    private static let green = img("AppIconLit"), amber = img("AppIconAmber"), off = img("AppIcon")
    private static var blink: Timer?
    private static var downloading: Bool?
    static let blinkPeriod = 0.8
    static var blinkStart = Date()
    static func blinkOn(_ d: Date) -> Bool { Int(max(0, d.timeIntervalSince(blinkStart)) / blinkPeriod) % 2 == 0 }

    static func update(downloading now: Bool) {
        guard downloading != now else { return }
        downloading = now
        blink?.invalidate(); blink = nil
        if now {
            blinkStart = Date()
            NSApp.applicationIconImage = amber
            let t = Timer(timeInterval: blinkPeriod, repeats: true) { _ in
                MainActor.assumeIsolated {
                    NSApp.applicationIconImage = blinkOn(Date().addingTimeInterval(0.02)) ? amber : off
                }
            }
            RunLoop.main.add(t, forMode: .common)
            blink = t
        } else {
            NSApp.applicationIconImage = green
        }
    }

    /// lille label i hjørnet af dock-ikonet, fx "64%" – nil fjerner den
    static func badge(_ text: String?) {
        if NSApp.dockTile.badgeLabel != text { NSApp.dockTile.badgeLabel = text }
    }

    /// ved lukning: tilbage til det slukkede ikon
    static func reset() {
        blink?.invalidate(); blink = nil
        NSApp.dockTile.badgeLabel = nil
        NSApp.applicationIconImage = off
    }
}

// MARK: - hjælpere

extension Int64 {
    var sizeText: String {
        let mb = Double(self) / 1_000_000
        if mb >= 1000 { return String(format: "%.1f gb", mb / 1000) }
        return "\(Int(mb.rounded())) mb"
    }
}

func speedText(_ bytesPerSecond: Double) -> String {
    let mb = bytesPerSecond / 1_000_000
    if mb >= 1 { return String(format: "%.1f mb/s", mb) }
    return "\(Int(bytesPerSecond / 1000)) kb/s"
}
