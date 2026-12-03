// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Incubation",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "incubation", targets: ["Incubation"]),
    ],
    targets: [
        // Pure data layer: original file formats in, plain Swift values out. No UI, no GPU, no audio.
        .target(name: "IncubationKit"),
        // The macOS app: Metal rendering, audio, windowing.
        .executableTarget(name: "Incubation", dependencies: ["IncubationKit"]),
        .testTarget(name: "IncubationKitTests", dependencies: ["IncubationKit"]),
    ]
)
