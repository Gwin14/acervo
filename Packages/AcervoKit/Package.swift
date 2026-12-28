// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AcervoKit",
    defaultLocalization: "pt-BR",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "AcervoKit", targets: ["AcervoKit"]),
        .library(name: "AcervoDesign", targets: ["AcervoDesign"]),
    ],
    targets: [
        .target(name: "AcervoKit"),
        .target(
            name: "AcervoDesign",
            dependencies: ["AcervoKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "AcervoKitTests", dependencies: ["AcervoKit"]),
        .testTarget(name: "AcervoDesignTests", dependencies: ["AcervoKit", "AcervoDesign"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
