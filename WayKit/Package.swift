// swift-tools-version: 6.0
import Foundation
import PackageDescription

// TMAP 지도 SDK 는 tools/tmap/install_map_sdk.sh 가 git 에 올라가지 않는 Vendor/TmapSDK 에 놓을 때만 씁니다.
// 없으면 WayTmapMap 은 비어 있고 앱은 Apple 지도를 씁니다. SwiftPM 은 이 파일을 읽은 결과를 내용만 보고 기억하므로
// 넣고 뺄 때는 그 스크립트(--remove)를 써서 기억한 결과도 지웁니다.
let tmapMapSDK = ["TMapSDK", "VSMSDK"]
let tmapMapSDKInstalled = tmapMapSDK.allSatisfy { name in
  FileManager.default.fileExists(atPath: "\(Context.packageDirectory)/Vendor/TmapSDK/\(name).xcframework/Info.plist")
}
let tmapMapBinaries: [Target] = tmapMapSDKInstalled ? tmapMapSDK.map { .binaryTarget(name: $0, path: "Vendor/TmapSDK/\($0).xcframework") } : []
let tmapMapDependencies: [Target.Dependency] = tmapMapSDKInstalled ? tmapMapSDK.map { .target(name: $0, condition: .when(platforms: [.iOS])) } : []
// 코드는 canImport(TMapSDK) 로 가릅니다. 이 정의는 SDK 를 넣거나 뺄 때 컴파일 명령을 바꿔
// 소스가 그대로여도 Xcode 가 WayTmapMap 을 다시 컴파일하게 합니다.
let tmapMapSettings: [SwiftSetting] = tmapMapSDKInstalled ? [.define("WAY_TMAP_MAP_SDK", .when(platforms: [.iOS]))] : []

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
    .target(name: "WayTmapMap", dependencies: ["WayDomain"] + tmapMapDependencies, swiftSettings: tmapMapSettings),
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
