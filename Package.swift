// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OMLXLive",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "OMLXLive", targets: ["OMLXLive"])],
    targets: [
        .target(name: "LiveCore", resources: [.embedInCode("GradeRules.json")]),
        .executableTarget(name: "OMLXLive", dependencies: ["LiveCore"]),
        .testTarget(name: "LiveCoreTests", dependencies: ["LiveCore", "OMLXLive"])
    ]
)
