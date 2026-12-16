// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Toller",
    platforms: [.macOS("13.3")],
    products: [.executable(name: "Toller", targets: ["Toller"])],
    targets: [
        .target(name: "TollerCore"),
        .binaryTarget(name: "llama", url: "https://github.com/ggml-org/llama.cpp/releases/download/b13024/llama-b13024-xcframework.zip",
                      checksum: "4f1e4db8a592047b1d10dfcc1b3ad696830f579daf9a2253252fe806fb7ad243"),
        .executableTarget(name: "Toller", dependencies: ["TollerCore", "llama"]),
        .executableTarget(name: "TollerCoreChecks", dependencies: ["TollerCore"], path: "Tests/TollerCoreChecks")
    ]
)
