// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UninstallerCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "UninstallerCore", path: "MyMacUninstaller/Engines"),
        .testTarget(name: "CoreTests", dependencies: ["UninstallerCore"], path: "Tests/Core")
    ]
)
