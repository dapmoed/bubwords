// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bubwords",
    // macOS 15: трёхмерное превью собрано на RealityKit (`RealityView`
    // и `RealityViewCameraContent` доступны с macOS 15).
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "BubwordsCore", targets: ["BubwordsCore"]),
        .library(name: "BubwordsGeometry", targets: ["BubwordsGeometry"]),
        .executable(name: "bubwords-cli", targets: ["bubwords-cli"]),
        .executable(name: "BubwordsApp", targets: ["BubwordsApp"])
    ],
    dependencies: [
        // Адаптер к Manifold (C++ interop) живёт в цели BubwordsGeometry (Задача 4).
        .package(url: "https://github.com/tomasf/manifold-swift.git", exact: "1.2.1")
    ],
    targets: [
        .target(
            name: "BubwordsCore",
            resources: [.copy("Resources/Ornaments"), .copy("Resources/Fonts")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "BubwordsGeometry",
            dependencies: [
                "BubwordsCore",
                .product(name: "Manifold", package: "manifold-swift")
            ],
            swiftSettings: [.interoperabilityMode(.Cxx), .swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "bubwords-cli",
            dependencies: ["BubwordsCore", "BubwordsGeometry"],
            // Публичный API BubwordsGeometry упоминает типы Manifold3D
            // (CrossSection), поэтому CLI тоже должен уметь их видеть.
            swiftSettings: [.interoperabilityMode(.Cxx), .swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "BubwordsApp",
            dependencies: [
                "BubwordsCore",
                "BubwordsGeometry",
                .product(name: "Manifold", package: "manifold-swift")
            ],
            // Публичный API BubwordsGeometry упоминает типы Manifold3D
            // (CrossSection), поэтому цель должна видеть модуль Manifold.
            // Сами исходники приложения Manifold3D не импортируют.
            swiftSettings: [.interoperabilityMode(.Cxx), .swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "BubwordsCoreTests",
            dependencies: ["BubwordsCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "BubwordsGeometryTests",
            dependencies: ["BubwordsGeometry", "BubwordsCore"],
            swiftSettings: [.interoperabilityMode(.Cxx), .swiftLanguageMode(.v6)]
        )
    ],
    swiftLanguageModes: [.v6]
)
