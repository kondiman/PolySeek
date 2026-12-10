// swift-tools-version:5.7
// PolySeek – enkel Soulseek-søgning i PolyPlay-stil. Motor: slskd (lægges ind i appen af build.sh).
// macOS 12+, Intel og Apple Silicon.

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
            ]
        ),
    ]
)
