// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "CinemaMac", platforms: [.macOS(.v14)], dependencies: [.package(path: ".local/Core")], targets: [.executableTarget(name: "CinemaMac", dependencies: [.product(name: "CinemaCore", package: "Core")])])
