// swift-tools-version: 6.0
import PackageDescription

// The code was written for Swift 5 language mode (no strict concurrency): keep that mode
// so the split into targets needs no unrelated churn, on a Swift 6 toolchain.
private func languageMode() -> [SwiftSetting] { [.swiftLanguageMode(.v5)] }

var targets: [Target] = [
    .target(name: "CStbImage", path: "Sources/CStbImage"),
    .target(name: "MistaraCore", dependencies: ["CStbImage"], path: "Sources/MistaraCore", swiftSettings: languageMode()),
    .executableTarget(name: "mistara", dependencies: ["MistaraCore"], path: "Sources/MistaraCLI", swiftSettings: languageMode()),
]
var products: [Product] = [.executable(name: "mistara", targets: ["mistara"])]

#if os(macOS)
targets.append(.executableTarget(name: "Mistara", dependencies: ["MistaraCore"], path: "Sources/MistaraApp", swiftSettings: languageMode()))
products.append(.executable(name: "Mistara", targets: ["Mistara"]))
#endif

let package = Package(
    name: "Mistara",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
