// swift-tools-version: 6.0
import Foundation
import PackageDescription

// TMAP 지도 SDK 는 tools/tmap/install_map_sdk.sh 가 git 에 올라가지 않는 Vendor/TmapSDK 에 놓을 때만 씁니다.
// 없으면 WayTmapMap 은 비어 있고 앱은 Apple 지도를 씁니다. 설치하거나 지운 뒤에는 Xcode 의 패키지 캐시를 다시 읽습니다.
let tmapMapSDK = ["TMapSDK", "VSMSDK"]
let tmapMapSDKInstalled = tmapMapSDK.allSatisfy { name in
  FileManager.default.fileExists(atPath: "\(Context.packageDirectory)/Vendor/TmapSDK/\(name).xcframework/Info.plist")
}
let tmapMapBinaries: [Target] = tmapMapSDKInstalled ? tmapMapSDK.map { .binaryTarget(name: $0, path: "Vendor/TmapSDK/\($0).xcframework") } : []
let tmapMapDependencies: [Target.Dependency] = tmapMapSDKInstalled ? tmapMapSDK.map { .target(name: $0, condition: .when(platforms: [.iOS])) } : []

let package = Package(
  name: "WayKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "WayKit", targets: ["WayDomain", "WayData", "WayCarScreens", "WayTmap"]),
    .library(name: "WayPassenger", targets: ["WayPassenger", "WayPassengerUI"]),
    .library(name: "WayTmapMap", targets: ["WayTmapMap"]),
  ],
  targets: [
    .target(name: "WayDomain"),
    .target(name: "WayData", dependencies: ["WayDomain"]),
    .target(name: "WayCarScreens", dependencies: ["WayDomain", "WayData"]),
    .target(name: "WayTmap", dependencies: ["WayDomain", "WayData"]),
    .target(name: "WayTmapMap", dependencies: ["WayDomain"] + tmapMapDependencies),
    .target(name: "WayPassenger", dependencies: ["WayDomain", "WayData"]),
    .target(name: "WayPassengerUI", dependencies: ["WayPassenger"]),
    .target(name: "WayTestSupport", dependencies: ["WayDomain"]),
    .testTarget(name: "WayDomainTests", dependencies: ["WayDomain", "WayTestSupport"]),
    .testTarget(name: "WayDataTests", dependencies: ["WayDomain", "WayData", "WayTestSupport"]),
    .testTarget(name: "WayCarScreensTests", dependencies: ["WayDomain", "WayData", "WayCarScreens", "WayTestSupport"]),
    .testTarget(name: "WayTmapTests", dependencies: ["WayDomain", "WayData", "WayTmap", "WayTestSupport"], resources: [.copy("Fixtures")]),
    .testTarget(name: "WayTmapMapTests", dependencies: ["WayDomain", "WayTmapMap"]),
    .testTarget(name: "WayPassengerTests", dependencies: ["WayDomain", "WayData", "WayPassenger", "WayTestSupport"], resources: [.copy("Fixtures")]),
  ] + tmapMapBinaries
)
