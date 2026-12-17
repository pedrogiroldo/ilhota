// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ilhota",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Ilhota",
            path: "Sources/Ilhota",
            linkerSettings: [.linkedFramework("EventKit"), .linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "IlhotaMediaHelper",
            path: "Sources/IlhotaMediaHelper"
        ),
    ],
    swiftLanguageModes: [.v5]
)
