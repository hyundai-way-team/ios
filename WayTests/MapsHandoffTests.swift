import CarPlay
import XCTest
@testable import Way
import WayDomain

@MainActor
final class MapsHandoffTests: XCTestCase {
  func testWithoutCarPlay_opensAppleMapsDirectionsOnPhone() throws {
    var opened: [URL] = []
    let handoff = MapsHandoff(openOnCar: { _, _ in XCTFail("CarPlay 가 없어요") }, openOnPhone: { opened.append($0) })
    try handoff.navigate(to: LatLng(37.5567, 126.942), name: "골목 입구")
    try handoff.openDefaultNavigation()
    XCTAssertEqual(["maps://?daddr=37.5567,126.942&dirflg=d", "maps://"], opened.map(\.absoluteString))
  }
}
