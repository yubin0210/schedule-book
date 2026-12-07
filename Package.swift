// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodayPlannerCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "TodayPlannerCore", targets: ["TodayPlannerCore"])],
    targets: [
        .target(name: "TodayPlannerCore", path: "TodayPlanner/Core"),
        .testTarget(name: "TodayPlannerCoreTests", dependencies: ["TodayPlannerCore"]),
    ]
)
