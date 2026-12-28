// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "InspectionCore", targets: [
    .target(name: "InspectionCore", path: "Core"),
    .testTarget(name: "InspectionTests", dependencies: ["InspectionCore"], path: "Tests")
])
