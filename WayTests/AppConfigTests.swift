import Foundation
import XCTest
@testable import Way

final class AppConfigTests: XCTestCase {
  private var arguments: UserDefaults!
  private let suite = "AppConfigTests"

  override func setUp() {
    arguments = UserDefaults(suiteName: suite)
    arguments.removePersistentDomain(forName: suite)
  }

  override func tearDown() {
    arguments.removePersistentDomain(forName: suite)
  }

  func testDefaults_whenNothingIsSet() {
    let config = AppConfig.load(info: [:], arguments: arguments)
    XCTAssertEqual(URL(string: "https://way.posktop.duckdns.org"), config.serverURL)
    XCTAssertFalse(config.demoMode)
  }

  func testInfoPlistValues_areUsed() {
    let config = AppConfig.load(info: ["WAYServerURL": "http://localhost:8080", "WAYDemoMode": "YES"], arguments: arguments)
    XCTAssertEqual(URL(string: "http://localhost:8080"), config.serverURL)
    XCTAssertTrue(config.demoMode)
  }

  func testLaunchArguments_overrideInfoPlist() {
    arguments.set("NO", forKey: "WAYDemoMode")
    arguments.set("https://staging.example.test", forKey: "WAYServerURL")
    let config = AppConfig.load(info: ["WAYServerURL": "http://localhost:8080", "WAYDemoMode": "YES"], arguments: arguments)
    XCTAssertEqual(URL(string: "https://staging.example.test"), config.serverURL)
    XCTAssertFalse(config.demoMode)
  }

  func testUnexpandedOrBrokenValues_fallBackToDefaults() {
    let unexpanded = AppConfig.load(info: ["WAYServerURL": "$(WAY_SERVER_URL)", "WAYDemoMode": "$(WAY_DEMO_MODE)"], arguments: arguments)
    XCTAssertEqual(AppConfig.defaultServerURL, unexpanded.serverURL)
    XCTAssertFalse(unexpanded.demoMode)

    let noScheme = AppConfig.load(info: ["WAYServerURL": "way.posktop.duckdns.org"], arguments: arguments)
    XCTAssertEqual(AppConfig.defaultServerURL, noScheme.serverURL)
  }

  func testTmapKey_comesOnlyFromInfoPlist_andEmptyMeansNone() {
    XCTAssertNil(AppConfig.load(info: [:], arguments: arguments).tmapAppKey)
    XCTAssertNil(AppConfig.load(info: ["TMAPAppKey": ""], arguments: arguments).tmapAppKey)
    XCTAssertNil(AppConfig.load(info: ["TMAPAppKey": "$(TMAP_APP_KEY)"], arguments: arguments).tmapAppKey)
    XCTAssertEqual("test-key", AppConfig.load(info: ["TMAPAppKey": " test-key "], arguments: arguments).tmapAppKey)
    arguments.set("other-key", forKey: "TMAPAppKey")
    XCTAssertEqual("test-key", AppConfig.load(info: ["TMAPAppKey": "test-key"], arguments: arguments).tmapAppKey)
  }

  func testTmapBaseUrl_isReadOnlyInDebugBuilds() {
    XCTAssertTrue(AppConfig.debugBuild, "시험은 Debug 로 빌드해요")
    let info = ["TMAPBaseURL": " http://localhost:8790 "]
    XCTAssertEqual(URL(string: "http://localhost:8790"), AppConfig.load(info: info, arguments: arguments, debugBuild: true).tmapBaseURL)
    XCTAssertNil(AppConfig.load(info: info, arguments: arguments, debugBuild: false).tmapBaseURL, "Release 는 늘 실제 TMAP 주소를 써요")
    XCTAssertNil(AppConfig.load(info: [:], arguments: arguments, debugBuild: true).tmapBaseURL)
    XCTAssertNil(AppConfig.load(info: ["TMAPBaseURL": ""], arguments: arguments, debugBuild: true).tmapBaseURL)
    XCTAssertNil(AppConfig.load(info: ["TMAPBaseURL": "$(TMAP_BASE_URL)"], arguments: arguments, debugBuild: true).tmapBaseURL)
    XCTAssertNil(AppConfig.load(info: ["TMAPBaseURL": "localhost:8790"], arguments: arguments, debugBuild: true).tmapBaseURL)
    arguments.set("http://localhost:9999", forKey: "TMAPBaseURL")
    XCTAssertNil(AppConfig.load(info: [:], arguments: arguments, debugBuild: true).tmapBaseURL, "실행 인자로는 바꾸지 않아요")
  }

  func testBuiltApp_readsServerFromXcconfig() {
    let info = Bundle.main.infoDictionary
    XCTAssertEqual("https://way.posktop.duckdns.org", info?["WAYServerURL"] as? String)
    XCTAssertNotNil(info?["UIApplicationSceneManifest"])
    XCTAssertEqual(["tmap", "tmapku"], info?["LSApplicationQueriesSchemes"] as? [String])
    XCTAssertNotNil(info?["TMAPAppKey"] as? String, "키가 없으면 빈 글자로 들어가요")
    XCTAssertNotNil(info?["TMAPBaseURL"] as? String, "TMAP_BASE_URL 이 없으면 빈 글자로 들어가요")
  }
}
