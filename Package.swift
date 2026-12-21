// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "halftone-wallpaper",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "halftone", path: "Sources/halftone",
                          resources: [.embedInCode("Shader.metal")])
    ]
)
