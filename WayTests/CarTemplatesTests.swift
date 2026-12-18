import CarPlay
import XCTest
@testable import Way
import WayCarScreens
import WayDomain

@MainActor
final class CarTemplatesTests: XCTestCase {
  func testInformationTemplate_carriesItemsAndButtons() {
    let content = CarInfoContent(
      title: "서연 님에게 가는 중",
      items: [CarInfoItem("동승자", "위치 공유 중"), CarInfoItem("남은 시간", "약 12분")],
      buttons: [CarButton("도착했어요", .arrived), CarButton("탑승 완료", .boarded, style: .confirm), CarButton("픽업 취소", .cancelPickup, style: .cancel)]
    )
    var tapped: [CarAction] = []
    let template = CarTemplates.information(content) { tapped.append($0) }
    XCTAssertEqual("서연 님에게 가는 중", template.title)
    XCTAssertEqual(["동승자", "남은 시간"], template.items.map(\.title))
    XCTAssertEqual(["위치 공유 중", "약 12분"], template.items.map(\.detail))
    XCTAssertEqual(["도착했어요", "탑승 완료", "픽업 취소"], template.actions.map(\.title))
    XCTAssertEqual([.normal, .confirm, .cancel], template.actions.map(\.textStyle))

    CarTemplates.update(template, with: CarInfoContent(title: "서연 님을 기다리는 중", items: [CarInfoItem("대기", "18:31:05 까지 기다려요")], buttons: [CarButton("탑승 완료", .boarded)])) { tapped.append($0) }
    XCTAssertEqual("서연 님을 기다리는 중", template.title)
    XCTAssertEqual(["대기"], template.items.map(\.title))
    XCTAssertEqual(["탑승 완료"], template.actions.map(\.title))
  }

  func testHomeSections_keepOrderAndHeaders() {
    let candidate = PickupCandidate(passenger: Contact(id: "c1", name: "이서연", phone: "01000001234"), place: nil, pickupPoint: LatLng(37.5567, 126.942))
    let content = CarScreens.home(prepared: candidate, history: [], demo: candidate, active: nil)
    let sections = CarTemplates.sections(content) { _ in }
    XCTAssertEqual(["준비한 픽업", "데모"], sections.map(\.header))
    XCTAssertEqual(["서연 님 데리러 가기"], sections[0].items.map(\.text))
  }

  func testCancelAlert_usesDestructiveForCancelAndCancelForKeep() {
    let alert = CarTemplates.alert(CarAlertContent(title: "서연 님 픽업을 취소할까요?", buttons: [CarButton("취소하기", .confirmCancel, style: .destructive), CarButton("계속하기", .keepPickup, style: .cancel)])) { _ in }
    XCTAssertEqual(["서연 님 픽업을 취소할까요?"], alert.titleVariants)
    XCTAssertEqual([.destructive, .cancel], alert.actions.map(\.style))
  }
}
