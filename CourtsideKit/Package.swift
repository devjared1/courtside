// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CourtsideKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StatKit", targets: ["StatKit"]),
        .library(name: "PeerSync", targets: ["PeerSync"]),
    ],
    targets: [
        // Games, box scores, season totals, CSV, storage and merging. Foundation only.
        .target(name: "StatKit"),
        // The encrypted phone-to-phone connection. Knows nothing about basketball beyond the messages.
        .target(name: "PeerSync", dependencies: ["StatKit"]),
        .testTarget(name: "StatKitTests", dependencies: ["StatKit"]),
        .testTarget(name: "PeerSyncTests", dependencies: ["PeerSync", "StatKit"]),
    ]
)
