// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FocusBright",
    platforms: [.macOS("15.0")],
    products: [
        .executable(name: "FocusBright", targets: ["FocusBright"])
    ],
    targets: [
        .target(name: "FocusBrightCore", path: "Sources/FocusBrightCore"),
        .executableTarget(
            name: "FocusBright",
            dependencies: ["FocusBrightCore"],
            path: "Sources/FocusBright"
        ),
        .testTarget(
            name: "FocusBrightCoreTests",
            dependencies: ["FocusBrightCore"],
            path: "Tests/FocusBrightCoreTests"
        ),
    ]
)
