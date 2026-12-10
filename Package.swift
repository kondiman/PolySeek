// swift-tools-version:5.9
// PolySeek – enkel Soulseek-søgning i PolyPlays look. Motor: slskd (lægges ind i appen af build.sh).
// Bygges kun til Intel (x86_64), macOS 12+. Kører også på Apple Silicon via Rosetta.

import PackageDescription

let package = Package(
    name: "PolySeek",
    platforms: [.macOS(.v12)],
    products: [.executable(name: "PolySeek", targets: ["PolySeek"])],
    targets: [
        .executableTarget(
            name: "PolySeek",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Security"),
                .linkedFramework("AVFoundation"),
            ]
        ),
    ]
)
