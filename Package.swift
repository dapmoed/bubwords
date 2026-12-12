// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bubwords",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BubwordsCore", targets: ["BubwordsCore"])
    ],
    dependencies: [
        // Адаптер к Manifold (C++ interop) появится в цели BubwordsGeometry (Задача 4).
        .package(url: "https://github.com/tomasf/manifold-swift.git", exact: "1.2.1")
    ],
    targets: [
        .target(
            name: "BubwordsCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "BubwordsCoreTests",
            dependencies: ["BubwordsCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ],
    swiftLanguageModes: [.v6]
)
