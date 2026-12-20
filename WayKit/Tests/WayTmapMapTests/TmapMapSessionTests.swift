import Foundation
import XCTest
import WayDomain
import WayTmapMap

@MainActor
final class TmapMapSessionTests: XCTestCase {
  private final class Logs: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func append(_ line: String) { lock.withLock { lines.append(line) } }
  }

  private let logs = Logs()

  private func session(key: String? = "test-key", sdkLinked: Bool = true) -> TmapMapSession {
    let logs = logs
    return TmapMapSession(appKey: key, sdkLinked: sdkLinked, log: { logs.append($0) })
  }

  private static let neverEnds: @Sendable (Duration) async throws -> Void = { _ in
    try await Task.sleep(for: .seconds(3_600))
  }

  func testEngine_isTmapOnlyWithTheSdkAndAKey() {
    XCTAssertEqual(.tmap, session().engine)
    XCTAssertEqual("test-key", session(key: "  test-key \n").appKey)
    XCTAssertEqual(.mapKit, session(sdkLinked: false).engine, "SDK 를 넣지 않은 빌드는 키가 있어도 Apple 지도예요")
    XCTAssertNil(session(sdkLinked: false).appKey)
    XCTAssertEqual(.mapKit, session(key: nil).engine)
    XCTAssertEqual(.mapKit, session(key: "").engine)
    XCTAssertEqual(.mapKit, session(key: "  \n").engine, "빈 키는 없는 키예요")
  }

  func testDefaultSdkFlag_followsTheBuild() {
    XCTAssertEqual(TmapMapSDK.isLinked ? .tmap : .mapKit, TmapMapSession(appKey: "test-key", log: { _ in }).engine)
  }

  func testAuthFailure_fallsBackToMapKitForTheRestOfTheSession() async {
    let session = session()
    let load = TmapMapLoad(session: session)
    let timer = load.start(sleep: Self.neverEnds)

    load.authFailed()
    await timer.value

    XCTAssertEqual(.authFailed, session.failure)
    XCTAssertEqual(.mapKit, session.engine)
    load.loaded()
    XCTAssertEqual(.mapKit, session.engine, "뒤늦게 지도가 떠도 Apple 지도로 남아요")
    TmapMapLoad(session: session).timedOut()
    XCTAssertEqual(.authFailed, session.failure, "처음 실패한 까닭만 남아요")
    XCTAssertEqual(1, logs.all.count)
    XCTAssertFalse(logs.all.joined().contains("test-key"), "로그에 키를 적지 않아요")
  }

  func testAuthFailure_afterTheMapLoaded_stillFallsBack() {
    let session = session()
    let load = TmapMapLoad(session: session)
    load.start(sleep: Self.neverEnds)
    load.loaded()
    XCTAssertEqual(.tmap, session.engine)

    load.authFailed()
    XCTAssertEqual(.authFailed, session.failure)
    XCTAssertEqual(.mapKit, session.engine)
  }

  func testTimeout_withoutTheMapLoading_fallsBack() async {
    let session = session()
    let load = TmapMapLoad(session: session)
    let asked = Logs()

    await load.start(sleep: { asked.append("\($0)") }).value

    XCTAssertEqual(["\(TmapMapSession.loadTimeout)"], asked.all)
    XCTAssertEqual(.seconds(5), TmapMapSession.loadTimeout)
    XCTAssertFalse(load.isLoaded)
    XCTAssertEqual(.loadTimedOut, session.failure)
    XCTAssertEqual(.mapKit, session.engine)
    XCTAssertEqual(["TMAP 지도가 5초 안에 뜨지 않음. 앱을 다시 켤 때까지 Apple 지도를 씁니다"], logs.all)
  }

  func testLoadedInTime_keepsTmap() async {
    let session = session()
    let load = TmapMapLoad(session: session)
    let timer = load.start(sleep: { _ in })

    load.loaded()
    await timer.value
    load.timedOut()

    XCTAssertTrue(load.isLoaded)
    XCTAssertNil(session.failure)
    XCTAssertEqual(.tmap, session.engine)
    XCTAssertEqual([], logs.all)
  }

  func testMapLeavingTheScreenBeforeLoading_isNotAFailure() async {
    let session = session()
    let load = TmapMapLoad(session: session)
    let timer = load.start(sleep: Self.neverEnds)

    load.stop()
    await timer.value

    XCTAssertNil(session.failure)
    XCTAssertEqual(.tmap, session.engine, "다시 들어오면 새 지도로 다시 해 봐요")
  }

  func testFailureWithoutAKey_isIgnored() {
    let session = session(key: nil)
    session.fail(.authFailed)
    XCTAssertNil(session.failure)
    XCTAssertEqual([], logs.all)
  }

  func testCamera_showsFourHundredMetersAroundThePin() {
    let pin = LatLng(37.5567, 126.942)
    let box = PickupMapCamera.bounds(around: pin)

    XCTAssertEqual(400, Geo.distanceMeters(LatLng(box.southWest.latitude, pin.longitude), LatLng(box.northEast.latitude, pin.longitude)), accuracy: 1)
    XCTAssertEqual(400, Geo.distanceMeters(LatLng(pin.latitude, box.southWest.longitude), LatLng(pin.latitude, box.northEast.longitude)), accuracy: 1)
    XCTAssertEqual(pin.latitude, (box.southWest.latitude + box.northEast.latitude) / 2, accuracy: 1e-9)
    XCTAssertEqual(pin.longitude, (box.southWest.longitude + box.northEast.longitude) / 2, accuracy: 1e-9)
  }
}
