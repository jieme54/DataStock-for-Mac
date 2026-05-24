// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "DataStock",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DataStock", targets: ["DataStock"])
    ],
    targets: [
        .executableTarget(
            name: "DataStock",
            path: "Sources/DataStock"
        )
    ]
)
