// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Kotolumi",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Kotolumi", targets: ["Kotolumi"]),
        .executable(name: "qt", targets: ["qt"]),
    ],
    dependencies: [
        // 更新の仕組み。版は scripts/sparkle-tools.sh(generate_appcast などの道具)と揃える
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "TranslateCore"),
        .executableTarget(
            name: "Kotolumi",
            dependencies: ["TranslateCore", .product(name: "Sparkle", package: "Sparkle")],
            // アプリの中の Contents/Frameworks の Sparkle.framework を読む
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "qt", dependencies: ["TranslateCore"]),
        .testTarget(name: "TranslateCoreTests", dependencies: ["TranslateCore"]),
    ],
    swiftLanguageModes: [.v5]
)
