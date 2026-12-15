// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GumpliCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "GumpliCore", targets: ["GumpliCore"]),
        .executable(name: "GumpliChecks", targets: ["GumpliChecks"])
    ],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1")],
    targets: [
        .target(name: "GumpliCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "GumpliChecks", dependencies: ["GumpliCore"]),
        .testTarget(name: "GumpliCoreTests", dependencies: ["GumpliCore"])
    ],
    swiftLanguageModes: [.v5]
)
