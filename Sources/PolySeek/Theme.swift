import SwiftUI

/// PolyPlay-stil: sølvhvid flade, grå detaljer, salviegrøn accent.
enum Theme {
    static let window   = Color(red: 0.925, green: 0.925, blue: 0.910)   // #ECECE8
    static let panel    = Color(red: 0.957, green: 0.957, blue: 0.945)   // #F4F4F1
    static let bar      = Color(red: 0.894, green: 0.894, blue: 0.878)   // #E4E4E0
    static let row      = Color(red: 0.969, green: 0.969, blue: 0.957)   // #F7F7F4
    static let line     = Color(red: 0.851, green: 0.851, blue: 0.831)   // #D9D9D4
    static let ink      = Color(red: 0.169, green: 0.169, blue: 0.165)   // #2B2B2A
    static let muted    = Color(red: 0.369, green: 0.369, blue: 0.357)   // #5E5E5B
    static let green    = Color(red: 0.498, green: 0.659, blue: 0.541)   // #7FA88A
    static let greenInk = Color(red: 0.247, green: 0.420, blue: 0.298)   // #3F6B4C
    static let greenBg  = Color(red: 0.890, green: 0.925, blue: 0.898)   // #E3ECE5
    static let amber    = Color(red: 0.541, green: 0.416, blue: 0.180)   // #8A6A2E
    static let knob     = Color(red: 0.604, green: 0.604, blue: 0.588)   // #9A9A96
    static let red      = Color(red: 0.70, green: 0.30, blue: 0.27)
}

extension Int64 {
    var sizeText: String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useMB, .useGB]
        return f.string(fromByteCount: self)
    }
}

func speedText(_ bytesPerSecond: Double) -> String {
    let mb = bytesPerSecond / 1_000_000
    if mb >= 1 { return String(format: "%.1f MB/s", mb).replacingOccurrences(of: ".", with: ",") }
    return "\(Int(bytesPerSecond / 1000)) KB/s"
}
