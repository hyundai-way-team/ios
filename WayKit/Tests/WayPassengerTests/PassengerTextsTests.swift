import Foundation
import WayPassenger
import XCTest

final class PassengerTextsTests: XCTestCase {
  func testAlerts_matchWebPushWording() {
    XCTAssertEqual(PassengerTexts.Alert(phase: .arrivingSoon, title: "곧 도착해요", body: "약 5분 뒤 픽업 위치에 도착해요. 지금 나와서 기다려 주세요."), PassengerTexts.arrivingSoonAlert())
    XCTAssertEqual(PassengerTexts.Alert(phase: .arrived, title: "차량이 픽업 위치에 도착했어요", body: "1분 30초 안에 탑승해 주세요."), PassengerTexts.arrivedAlert(waitSeconds: 90))
  }

  func testAlertForView_onlyArrivingSoonAndArrived() throws {
    var view = try PassengerViewTests.view("passenger-view-arrived")
    XCTAssertEqual("1분 안에 탑승해 주세요.", PassengerTexts.alert(for: view)?.body)
    view.phase = .arrivingSoon
    XCTAssertEqual("곧 도착해요", PassengerTexts.alert(for: view)?.title)
    for phase in [PassengerView.Phase.enRoute, .boarded, .closed] {
      view.phase = phase
      XCTAssertNil(PassengerTexts.alert(for: view))
    }
  }

  func testWaitAndMinutes() {
    XCTAssertEqual("1분", PassengerTexts.waitText(60))
    XCTAssertEqual("1분 30초", PassengerTexts.waitText(90))
    XCTAssertEqual("45초", PassengerTexts.waitText(45))
    XCTAssertEqual("약 1분", PassengerTexts.minutesText(10))
    XCTAssertEqual("약 12분", PassengerTexts.minutesText(720))
  }

  func testHeadline_followsPhaseLikeTheWebPage() throws {
    let enRoute = try PassengerViewTests.view("passenger-view-en-route")
    XCTAssertEqual(
      PassengerTexts.Headline(title: "도윤 님이 데리러 가고 있어요", detail: "09:55 도착 예정 · 약 12분 남았어요"),
      PassengerTexts.headline(enRoute, now: enRoute.serverNow)
    )

    var soon = enRoute
    soon.phase = .arrivingSoon
    XCTAssertEqual("약 12분 뒤 픽업 위치에 도착해요", PassengerTexts.headline(soon, now: soon.serverNow).detail)

    let arrived = try PassengerViewTests.view("passenger-view-arrived")
    let endsAt = try XCTUnwrap(arrived.timer?.endsAt)
    XCTAssertEqual("1분 안에 탑승해 주세요", PassengerTexts.headline(arrived, now: endsAt - 1).detail)
    XCTAssertEqual("대기 시간이 지났어요", PassengerTexts.headline(arrived, now: endsAt).detail)

    var boarded = arrived
    boarded.phase = .boarded
    XCTAssertEqual("탑승이 완료되었어요", PassengerTexts.headline(boarded, now: 0).title)
    boarded.phase = .closed
    XCTAssertEqual("픽업이 끝났어요", PassengerTexts.headline(boarded, now: 0).title)
  }

  func testVehicleLine() throws {
    XCTAssertEqual("12가 3456 | 흰색 아반떼", PassengerTexts.vehicleLine(try PassengerViewTests.view("passenger-view-new")))
  }

  func testCountdown_usesServerClockOffset() {
    let countdown = PassengerCountdown(clockOffsetMillis: 3_000)
    XCTAssertEqual(57_000, countdown.localMillis(serverMillis: 60_000))
    XCTAssertEqual(57, countdown.secondsLeft(until: 60_000, localNow: 0))
    XCTAssertEqual(1, countdown.secondsLeft(until: 60_000, localNow: 56_001))
    XCTAssertEqual(0, countdown.secondsLeft(until: 60_000, localNow: 57_000))
    XCTAssertEqual(0, countdown.secondsLeft(until: 60_000, localNow: 99_000))
    XCTAssertEqual(57, countdown.localDate(serverMillis: 60_000).timeIntervalSince1970)
  }
}
