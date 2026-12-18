import CarPlay
import XCTest
@testable import Way
import WayData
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

  private let alley = LatLng(37.5567, 126.942)

  func testTmapChosenAndInstalled_opensTheSchemeOnPhone_andForTheCar() throws {
    var opened: [URL] = []
    let handoff = MapsHandoff(app: { .tmap }, canOpen: { $0.scheme == "tmap" }, openOnCar: { _, _ in XCTFail("CarPlay 가 없어요") }, openOnPhone: { opened.append($0) })
    try handoff.navigate(to: alley, name: "골목 입구")
    try handoff.openDefaultNavigation()
    let scheme = TmapLinks.unofficialScheme(name: "골목 입구", destination: alley)
    XCTAssertEqual([scheme, URL(string: "tmap://")!], opened)
    XCTAssertEqual(scheme, handoff.carDirections(to: alley, name: "골목 입구"))
    XCTAssertTrue(handoff.tmapInstalled)
  }

  func testTmapWithAKey_usesTheOfficialLinkOnPhone_butTheSchemeForTheCar() throws {
    var opened: [URL] = []
    let handoff = MapsHandoff(app: { .tmap }, tmapAppKey: "test-key", canOpen: { _ in true }, openOnCar: { _, _ in }, openOnPhone: { opened.append($0) })
    try handoff.navigate(to: alley, name: "골목 입구")
    XCTAssertEqual([TmapLinks.appRoute(appKey: "test-key", name: "골목 입구", destination: alley)], opened)
    XCTAssertEqual(TmapLinks.unofficialScheme(name: "골목 입구", destination: alley), handoff.carDirections(to: alley, name: "골목 입구"))
  }

  func testTmapChosenButMissing_fallsBackToAppleMaps() throws {
    var opened: [URL] = []
    let handoff = MapsHandoff(app: { .tmap }, canOpen: { _ in false }, openOnCar: { _, _ in }, openOnPhone: { opened.append($0) })
    try handoff.navigate(to: alley, name: "골목 입구")
    try handoff.openDefaultNavigation()
    XCTAssertEqual([MapsLinks.directions(to: alley), MapsLinks.maps], opened)
    XCTAssertEqual(MapsLinks.directions(to: alley), handoff.carDirections(to: alley, name: "골목 입구"))
    XCTAssertFalse(handoff.tmapInstalled)
  }
}
