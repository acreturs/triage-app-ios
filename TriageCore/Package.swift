// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TriageCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TriageCore", targets: ["TriageCore"])],
    targets: [
        .target(name: "TriageCore"),
        .testTarget(name: "TriageCoreTests", dependencies: ["TriageCore"], resources: [.copy("Fixtures")]),
    ]
)
