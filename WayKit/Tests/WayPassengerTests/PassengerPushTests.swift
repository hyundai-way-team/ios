import Foundation
import WayData
import WayPassenger
import WayTestSupport
import XCTest

final class PassengerPushTests: XCTestCase {
  func testPushToken_isLowercaseHex() {
    let token = PushToken(deviceToken: Data([0x00, 0x01, 0xab, 0xff]), environment: .production)
    XCTAssertEqual("0001abff", token.hex)
    XCTAssertEqual("production", token.environment.rawValue)
  }

  func testEnvironment_followsTheSigningProfile() {
    func profile(_ aps: String?) -> Data {
      let entitlements = aps.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
      let plist = #"<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>Name</key><string>WAY Clip</string><key>Entitlements</key><dict>"# + entitlements + "</dict></dict></plist>"
      return Data([0x30, 0x82, 0x0f, 0x00, 0x06, 0x09]) + Data(plist.utf8) + Data([0xa0, 0x82, 0x00, 0x00])
    }
    XCTAssertEqual(.development, PushEnvironment.of(provisioningProfile: profile("development")))
    XCTAssertEqual(.production, PushEnvironment.of(provisioningProfile: profile("production")))
    XCTAssertEqual(.production, PushEnvironment.of(provisioningProfile: profile(nil)))
    XCTAssertEqual(.production, PushEnvironment.of(provisioningProfile: nil))
    XCTAssertEqual(.production, PushEnvironment.of(provisioningProfile: Data("not a profile".utf8)))
  }

  func testLedger_showsEachPhaseOnce_whicheverAlertComesFirst() {
    var ledger = PassengerAlertLedger()
    XCTAssertTrue(ledger.claim(.arrivingSoon))
    XCTAssertFalse(ledger.claimRemote(kind: "ARRIVING_SOON"))
    XCTAssertTrue(ledger.claimRemote(kind: "ARRIVED"))
    XCTAssertFalse(ledger.claim(.arrived))
  }

  func testLedger_alwaysShowsRemoteAlertsWithoutAPhase() {
    var ledger = PassengerAlertLedger()
    XCTAssertTrue(ledger.claimRemote(kind: "ETA_CHANGED"))
    XCTAssertTrue(ledger.claimRemote(kind: "ETA_CHANGED"))
    XCTAssertTrue(ledger.claimRemote(kind: nil))
  }

  func testLedger_resetsForTheNextLink() {
    var ledger = PassengerAlertLedger()
    XCTAssertTrue(ledger.claim(.arrived))
    ledger.reset()
    XCTAssertTrue(ledger.claimRemote(kind: "ARRIVED"))
  }
}

@MainActor
final class PassengerPushRegistrarTests: XCTestCase {
  private let clock = ManualClock()
  private let route = "POST /api/p/\(Frames.token)/apns"
  private let first = PushToken(deviceToken: Data([0x0a, 0x0b]), environment: .development)
  private let second = PushToken(deviceToken: Data([0x0c, 0x0d]), environment: .development)

  private func registrar() -> PassengerPushRegistrar {
    PassengerPushRegistrar(clock: clock) { [clock] link in
      PassengerClient(link: link, session: PassengerStubProtocol.session(), clock: clock)
    }
  }

  private func posts() -> [String] {
    PassengerStubProtocol.requests.filter { $0.request.url?.path.hasSuffix("/apns") == true }.map { String(decoding: $0.body ?? Data(), as: UTF8.self) }
  }

  private func waitUntil(_ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<200 where !condition() {
      try? await Task.sleep(nanoseconds: 5_000_000)
      await drainMainActor()
    }
    XCTAssertTrue(condition(), file: file, line: line)
  }

  func testRegistersOnce_andAgainOnTheNextActivation() async {
    PassengerStubProtocol.reset([route: .http(status: 204, body: "")])
    let registrar = registrar()
    registrar.register(link: Frames.link, token: first)
    await waitUntil { !registrar.isRegistering }
    XCTAssertEqual(1, posts().count)
    registrar.register(link: Frames.link, token: first)
    await waitUntil { !registrar.isRegistering }
    XCTAssertEqual(2, posts().count)
  }

  func testFailures_areRetriedWithBackoff_untilTheServerAnswers() async {
    PassengerStubProtocol.reset([route: .failure(.notConnectedToInternet)])
    let registrar = registrar()
    registrar.register(link: Frames.link, token: first)
    await waitUntil { self.posts().count == 1 && self.clock.pendingSleeps == 1 }
    registrar.register(link: Frames.link, token: first)
    await clock.advance(by: 1_999)
    XCTAssertEqual(1, posts().count)
    await clock.advance(by: 2)
    await waitUntil { self.posts().count == 2 && self.clock.pendingSleeps == 1 }

    PassengerStubProtocol.reset([route: .http(status: 503, body: "")])
    await clock.advance(by: 5_001)
    await waitUntil { self.posts().count == 1 && self.clock.pendingSleeps == 1 }
    PassengerStubProtocol.reset([route: .http(status: 204, body: "")])
    await clock.advance(by: 10_001)
    await waitUntil { !registrar.isRegistering }
    XCTAssertEqual(1, posts().count)
    XCTAssertEqual(0, clock.pendingSleeps)
  }

  func testRefusedRegistrations_areNotRetried() async {
    PassengerStubProtocol.reset([route: .http(status: 410, body: "")])
    let registrar = registrar()
    registrar.register(link: Frames.link, token: first)
    await waitUntil { !registrar.isRegistering }
    await clock.advance(by: 60_000)
    await drainMainActor()
    XCTAssertEqual(1, posts().count)
  }

  func testNewToken_replacesTheRetryOfTheOldOne() async {
    PassengerStubProtocol.reset([route: .http(status: 503, body: "")])
    let registrar = registrar()
    registrar.register(link: Frames.link, token: first)
    await waitUntil { self.posts().count == 1 && self.clock.pendingSleeps == 1 }
    registrar.register(link: Frames.link, token: second)
    await waitUntil { self.posts().count == 2 && self.clock.pendingSleeps == 1 }
    await clock.advance(by: 2_001)
    await waitUntil { self.posts().count == 3 && self.clock.pendingSleeps == 1 }
    XCTAssertEqual(["0a0b", "0c0d", "0c0d"], posts().map { $0.contains("0a0b") ? "0a0b" : "0c0d" })
  }
}
