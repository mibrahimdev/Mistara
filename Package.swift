// swift-tools-version: 6.0
import PackageDescription

// The code was written for Swift 5 language mode (no strict concurrency): keep that mode
// so the split into targets needs no unrelated churn, on a Swift 6 toolchain.
private func languageMode() -> [SwiftSetting] { [.swiftLanguageMode(.v5)] }

#if os(macOS)
// On macOS, Mistara.app/Contents/MacOS/Mistara is both the window and the command line.
// Defining only `Mistara` here also avoids a `mistara` vs `Mistara` case collision on APFS.
let targets: [Target] = [
    .target(name: "MistaraCore", path: "Sources/MistaraCore", swiftSettings: languageMode()),
    .executableTarget(name: "Mistara", dependencies: ["MistaraCore"], path: "Sources/MistaraApp", swiftSettings: languageMode()),
]
let products: [Product] = [.executable(name: "Mistara", targets: ["Mistara"])]
#else
let targets: [Target] = [
    .target(name: "CStbImage", path: "Sources/CStbImage"),
    .target(name: "MistaraCore", dependencies: ["CStbImage"], path: "Sources/MistaraCore", swiftSettings: languageMode()),
    .executableTarget(name: "MistaraCLI", dependencies: ["MistaraCore"], path: "Sources/MistaraCLI", swiftSettings: languageMode()),
]
let products: [Product] = [.executable(name: "mistara", targets: ["MistaraCLI"])]
#endif

let package = Package(
    name: "Mistara",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
