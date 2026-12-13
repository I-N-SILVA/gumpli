// swift-tools-version: 6.0
import PackageDescription

let package = Package(name: "GumpliUI", platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "GumpliUI", targets: ["GumpliUI"])],
    dependencies: [.package(path: "../GumpliCore")],
    targets: [.target(name: "GumpliUI", dependencies: ["GumpliCore"])],
    swiftLanguageModes: [.v5])
