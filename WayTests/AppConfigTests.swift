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

  func testBuiltApp_readsServerFromXcconfig() {
    let info = Bundle.main.infoDictionary
    XCTAssertEqual("https://way.posktop.duckdns.org", info?["WAYServerURL"] as? String)
    XCTAssertNotNil(info?["UIApplicationSceneManifest"])
  }
}
