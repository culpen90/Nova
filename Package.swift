// swift-tools-version: 5.10
import Foundation
import PackageDescription

let prefix = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: ".vendor/local").path
let package = Package(
    name: "Nova",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Nova", targets: ["Nova"])],
    targets: [
        .target(name: "LocalSpeech", cSettings: [.unsafeFlags(["-I", prefix + "/include"])],
            linkerSettings: [
                .unsafeFlags(["-L", prefix + "/lib"]),
                .linkedLibrary("whisper"), .linkedLibrary("ggml"), .linkedLibrary("ggml-cpu"),
                .linkedLibrary("ggml-blas"), .linkedLibrary("ggml-metal"), .linkedLibrary("ggml-base"),
                .linkedLibrary("c++"), .linkedFramework("Accelerate"), .linkedFramework("Metal"),
                .linkedFramework("MetalKit"), .linkedFramework("Foundation")
            ]),
        .target(name: "NovaCore", dependencies: ["LocalSpeech"]),
        .executableTarget(name: "Nova", dependencies: ["NovaCore"]),
        .testTarget(name: "NovaCoreTests", dependencies: ["NovaCore", "Nova"])
    ])
