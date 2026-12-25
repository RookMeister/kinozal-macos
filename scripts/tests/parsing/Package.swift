// swift-tools-version: 6.0
// The site's page parsers with their checks, without the rest of the app. scripts/tests/run.sh puts the app's files
// beside the checks and builds this in build/check/parsing-tests, with the package versions the app itself is built with.

import PackageDescription

let package = Package(
    name: "ParsingTests",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", "2.0.0" ..< "999.0.0"),
        .package(url: "https://github.com/sindresorhus/Defaults.git", "9.0.0" ..< "999.0.0"),
        .package(url: "https://github.com/apple/swift-algorithms.git", "1.0.0" ..< "999.0.0"),
        .package(url: "https://github.com/apple/swift-collections.git", "1.0.0" ..< "999.0.0"),
        .package(url: "https://github.com/nicklockwood/LRUCache.git", "1.0.0" ..< "999.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "ParsingTests",
            dependencies: [
                .product(name: "SwiftSoup", package: "SwiftSoup"),
                .product(name: "Defaults", package: "Defaults"),
                .product(name: "Algorithms", package: "swift-algorithms"),
                .product(name: "OrderedCollections", package: "swift-collections"),
                .product(name: "LRUCache", package: "LRUCache"),
            ]
        ),
    ]
)
