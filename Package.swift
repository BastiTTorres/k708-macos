// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "k708-macos",
    platforms: [.macOS(.v13)],
    targets: [
        // Codec, imagen y plan de subida. No toca hardware.
        .target(name: "K708Core"),
        // Transporte IOKit. Solo acepta lecturas conocidas (ReadRequest) o un UploadPlan.
        .target(name: "K708HID", dependencies: ["K708Core"]),
        .executableTarget(name: "k708", dependencies: ["K708Core", "K708HID"]),
        .executableTarget(name: "K708App", dependencies: ["K708Core", "K708HID"]),
        .testTarget(name: "K708CoreTests", dependencies: ["K708Core"]),
        .testTarget(name: "K708HIDTests", dependencies: ["K708HID"]),
        .testTarget(name: "K708AppTests", dependencies: ["K708App", "K708Core"]),
    ]
)
