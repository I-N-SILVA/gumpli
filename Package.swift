// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Gumpli",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Gumpli", targets: ["Pesty"])
    ],
    dependencies: [.package(path: "Packages/GumpliCore"), .package(path: "Packages/GumpliUI")],
    targets: [
        .executableTarget(
            name: "Pesty",
            dependencies: [.product(name: "GumpliCore", package: "GumpliCore"),
                           .product(name: "GumpliUI", package: "GumpliUI")],
            path: "Sources/Pesty",
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ]
        ),
        .testTarget(
            name: "PestyTests",
            dependencies: ["Pesty"],
            path: "Tests/PestyTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
