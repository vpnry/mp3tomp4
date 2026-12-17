// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MP3toMP4",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "MP3toMP4Core",
            targets: ["MP3toMP4Core"]
        ),
        .executable(
            name: "MP3toMP4",
            targets: ["MP3toMP4"]
        )
    ],
    targets: [
        .target(
            name: "MP3toMP4Core",
            path: "Sources/MP3toMP4Core"
        ),
        .executableTarget(
            name: "MP3toMP4",
            dependencies: ["MP3toMP4Core"],
            path: "Sources/MP3toMP4"
        ),
        .testTarget(
            name: "MP3toMP4Tests",
            dependencies: ["MP3toMP4Core"],
            path: "Tests/MP3toMP4Tests"
        )
    ]
)
