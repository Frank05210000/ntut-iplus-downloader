// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NTUTiPlusDownloader",
    defaultLocalization: "zh-Hant",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "NTUTCore",
            targets: ["NTUTCore"]
        ),
        .executable(
            name: "NTUTiPlusDownloader",
            targets: ["NTUTiPlusApp"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.5")
    ],
    targets: [
        .target(
            name: "NTUTCore",
            dependencies: [
                .product(name: "SwiftSoup", package: "SwiftSoup")
            ],
            path: "Sources/NTUTCore"
        ),
        .executableTarget(
            name: "NTUTiPlusApp",
            dependencies: [
                "NTUTCore"
            ],
            path: "Sources/NTUTiPlusApp"
        ),
        .executableTarget(
            name: "NTUTCoreVerifier",
            dependencies: [
                "NTUTCore"
            ],
            path: "Sources/NTUTCoreVerifier"
        ),
        .testTarget(
            name: "NTUTCoreTests",
            dependencies: [
                "NTUTCore"
            ],
            path: "Tests/NTUTCoreTests"
        )
    ]
)
