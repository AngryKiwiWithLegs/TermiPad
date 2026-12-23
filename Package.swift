// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TermiPad",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TermiPad", targets: ["TermiPad"])
    ],
    dependencies: [
        // M6 remote terminal: terminal emulation + pseudo-terminal process (docs/m6-remote-terminal.md).
        // Held at 1.11.x: 1.12 and later compile a Metal shader, which needs an extra Xcode component on every build machine.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", .upToNextMinor(from: "1.11.2"))
    ],
    targets: [
        .executableTarget(
            name: "TermiPad",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources"
        ),
        .testTarget(
            name: "TermiPadTests",
            dependencies: ["TermiPad"],
            path: "Tests/TermiPadTests"
        )
    ]
)
