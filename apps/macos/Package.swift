// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "iNetwork",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "iNetwork", targets: ["iNetwork"])
    ],
    targets: [
        .executableTarget(
            name: "iNetwork",
            path: "sources/inetwork",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault")
            ]
        )
    ]
)
