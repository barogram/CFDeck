// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CFDeck",
    platforms: [.macOS(.v14), .iOS(.v18)],
    targets: [
        .target(name: "CFDeckCore", path: "Apple/CFDeck/Core"),
        .testTarget(name: "CFDeckCoreTests", dependencies: ["CFDeckCore"], path: "Apple/Tests")
    ],
    swiftLanguageModes: [.v5]
)
