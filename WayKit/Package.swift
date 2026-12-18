// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "WayKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "WayKit", targets: ["WayDomain", "WayData", "WayCarScreens"]),
    .library(name: "WayPassenger", targets: ["WayPassenger", "WayPassengerUI"]),
  ],
  targets: [
    .target(name: "WayDomain"),
    .target(name: "WayData", dependencies: ["WayDomain"]),
    .target(name: "WayCarScreens", dependencies: ["WayDomain", "WayData"]),
    .target(name: "WayPassenger", dependencies: ["WayDomain", "WayData"]),
    .target(name: "WayPassengerUI", dependencies: ["WayPassenger"]),
    .target(name: "WayTestSupport", dependencies: ["WayDomain"]),
    .testTarget(name: "WayDomainTests", dependencies: ["WayDomain", "WayTestSupport"]),
    .testTarget(name: "WayDataTests", dependencies: ["WayDomain", "WayData", "WayTestSupport"]),
    .testTarget(name: "WayCarScreensTests", dependencies: ["WayDomain", "WayData", "WayCarScreens", "WayTestSupport"]),
    .testTarget(name: "WayPassengerTests", dependencies: ["WayDomain", "WayData", "WayPassenger", "WayTestSupport"], resources: [.copy("Fixtures")]),
  ]
)
