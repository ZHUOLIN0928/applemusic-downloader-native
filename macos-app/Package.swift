// swift-tools-version: 6.0
import Foundation
import PackageDescription

let cltTestingMacroPlugin = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let hasCLTTestingPlugin = FileManager.default.fileExists(atPath: cltTestingMacroPlugin)

let testSwiftSettings: [SwiftSetting] = hasCLTTestingPlugin
    ? [.unsafeFlags(["-load-plugin-library", cltTestingMacroPlugin])]
    : []

let package = Package(
    name: "AMDLNative",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "AMDLCore", targets: ["AMDLCore"]),
        .executable(name: "AMDLApp", targets: ["AMDLApp"])
    ],
    targets: [
        .target(
            name: "AMDLCore",
            path: "Sources/AMDLCore"
        ),
        .executableTarget(
            name: "AMDLApp",
            dependencies: ["AMDLCore"],
            path: "Sources/AMDLApp"
        ),
        .testTarget(
            name: "AMDLCoreTests",
            dependencies: ["AMDLCore"],
            path: "Tests/AMDLCoreTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
