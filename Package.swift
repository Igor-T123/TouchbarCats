// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TouchbarCats",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "CatsCore"),
        .executableTarget(name: "TouchbarCats", dependencies: ["CatsCore"]),
        .executableTarget(name: "CatsCoreChecks", dependencies: ["CatsCore"]),
    ]
)
