import Foundation
import WayData
import WayPassenger
import XCTest

final class PassengerViewTests: XCTestCase {
  static func fixture(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  static func view(_ name: String) throws -> PassengerView {
    try JSONDecoder().decode(PassengerView.self, from: fixture(name))
  }

  func testNewLink_beforeTheCarReports() throws {
    let view = try Self.view("passenger-view-new")
    XCTAssertEqual(.enRoute, view.phase)
    XCTAssertEqual("도윤", view.driverCallName)
    XCTAssertEqual("서연", view.passengerCallName)
    XCTAssertEqual(PassengerView.Vehicle(description: "흰색 아반떼", plateNumber: "12가 3456"), view.vehicle)
    XCTAssertEqual("신촌 XX 빌라 골목 입구 앞", view.pickup.title)
    XCTAssertEqual(LatLngDto(lat: 37.5567, lng: 126.942), view.pickup.location)
    XCTAssertNil(view.car)
    XCTAssertNil(view.timer)
    XCTAssertFalse(view.linkOpened)
    XCTAssertEqual(SharingWire.notYet, view.sharing)
    XCTAssertEqual(20 * 60, view.secondsLeft(serverNow: view.serverNow))
  }

  func testEnRoute_withCarWalkAndEtaChange() throws {
    let view = try Self.view("passenger-view-en-route")
    XCTAssertEqual(.enRoute, view.phase)
    let car = try XCTUnwrap(view.car)
    XCTAssertEqual(720, car.remainingSeconds)
    XCTAssertEqual(3_200, car.remainingMeters)
    XCTAssertEqual(LatLngDto(lat: 37.559, lng: 126.946), car.location)
    XCTAssertEqual(720, view.secondsLeft(serverNow: view.serverNow))
    XCTAssertEqual(view.arrivalAt, view.etaChange?.to)
    XCTAssertEqual(3, view.walk?.path.count)
    XCTAssertEqual(120, view.walk?.meters)
    XCTAssertEqual(3, view.carRoute?.count)
    XCTAssertEqual(SharingWire.sharing, view.sharing)
    XCTAssertTrue(view.linkOpened)
    XCTAssertNotNil(view.me)
  }

  func testArrived_hasServerTimer() throws {
    let view = try Self.view("passenger-view-arrived")
    XCTAssertEqual(.arrived, view.phase)
    let timer = try XCTUnwrap(view.timer)
    XCTAssertEqual(60, timer.waitSeconds)
    XCTAssertEqual(timer.startedAt + 60_000, timer.endsAt)
    XCTAssertTrue(view.late)
    XCTAssertFalse(view.phase.isEnded)
  }

  func testDecode_toleratesMissingOptionalFieldsAndUnknownOnes() throws {
    let json = #"""
    {"phase":"CLOSED","serverNow":5,"driverName":"김도윤","driverCallName":"도윤","passengerCallName":"서연",
     "vehicle":{"description":"흰색 아반떼","plateNumber":"12가 3456"},
     "pickup":{"location":{"lat":37.5,"lng":127.0},"title":"앞","detail":""},
     "arrivalAt":1000,"someday":"new field"}
    """#
    let view = try JSONDecoder().decode(PassengerView.self, from: Data(json.utf8))
    XCTAssertEqual(.closed, view.phase)
    XCTAssertTrue(view.phase.isEnded)
    XCTAssertFalse(view.late)
    XCTAssertFalse(view.walkFailed)
    XCTAssertEqual(SharingWire.notYet, view.sharing)
    XCTAssertNil(view.carRoute)
    XCTAssertEqual(0, view.secondsLeft(serverNow: 2_000))
  }

  func testPhases_onlyBoardedAndClosedEnd() {
    XCTAssertEqual([.boarded, .closed], [PassengerView.Phase.enRoute, .arrivingSoon, .arrived, .boarded, .closed].filter(\.isEnded))
  }
}
