// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AppStarter",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "AppStarter", targets: ["AppStarter"])],
    targets: [.executableTarget(name: "AppStarter")],
    swiftLanguageModes: [.v5]
)
