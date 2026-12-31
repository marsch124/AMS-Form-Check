// swift-tools-version: 5.9
// The rules of AMS Form Check: what a clip, a movement and a mark are, which clip is "last time",
// how two clips are lined up, and how two copies of the file become one. No screen and no disk here.
// 🚨 Nothing real ever lives in this repository: every example, test and picture uses invented clips.
import PackageDescription

let package = Package(
    name: "FormCheckCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "FormCheckCore", targets: ["FormCheckCore"])],
    targets: [
        .target(name: "FormCheckCore"),
        .testTarget(name: "FormCheckCoreTests", dependencies: ["FormCheckCore"]),
    ]
)
