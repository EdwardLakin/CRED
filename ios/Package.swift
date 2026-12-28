// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "InspectionCore", platforms: [.macOS(.v13), .iOS(.v17)], targets: [
    .target(name: "InspectionCore", path: "Core"),
    .testTarget(name: "InspectionTests", dependencies: ["InspectionCore"], path: "Tests")
])
