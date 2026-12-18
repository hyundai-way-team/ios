import XCTest
@testable import Way
import WayCarScreens
import WayDomain

@MainActor
final class AppModelTests: XCTestCase {
  private final class Host: CarScreenHost {
    var homes: [CarHomeContent] = []
    var infos: [CarInfoContent] = []

    func showHome(_ content: CarHomeContent) { homes.append(content) }
    func pushInfo(_ content: CarInfoContent) { infos.append(content) }
    func updateInfo(_ content: CarInfoContent) { infos.append(content) }
    func showPickup(_ content: CarInfoContent) { infos.append(content) }
    func popToHome() {}
    func presentAlert(_ content: CarAlertContent) {}
    func dismissAlert() {}
    func open(_ url: URL) {}
  }

  private let suite = "AppModelTests"
  private var defaults: UserDefaults!
  private var historyFile: URL!

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
    historyFile = FileManager.default.temporaryDirectory.appendingPathComponent("AppModelTests-\(UUID().uuidString).json")
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: historyFile)
  }

  func testDemoMode_carHomeShowsPreparedHistoryAndDemo_andDemoPickupCanStart() async throws {
    let model = AppModel(config: AppConfig(serverURL: AppConfig.defaultServerURL, demoMode: true), defaults: defaults, historyFile: historyFile)
    model.prepared.save(AppModel.demoCandidate)
    let host = Host()
    await model.carSession.attach(host)
    defer { model.carSession.detach() }

    let home = try XCTUnwrap(host.homes.last)
    XCTAssertEqual(["준비한 픽업", "최근 픽업", "데모"], home.sections.map(\.title))

    await model.carSession.select("demo")
    let confirm = try XCTUnwrap(host.infos.last)
    XCTAssertEqual(["출발"], confirm.buttons.map(\.title), "\(confirm)")
  }
}
