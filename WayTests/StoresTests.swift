import XCTest
@testable import Way
import WayCarScreens
import WayData
import WayDomain

@MainActor
final class StoresTests: XCTestCase {
  private var defaults: UserDefaults!
  private let suite = "StoresTests"

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
    defaults.removePersistentDomain(forName: suite)
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
  }

  func testPreparedPickup_survivesRestart_andTellsCarScreen() {
    let candidate = PickupCandidate(
      passenger: Contact(id: "c1", name: "이서연", phone: "01000001234"),
      place: Place(id: "villa", name: "신촌 XX 빌라", address: "서울", location: LatLng(37.5571, 126.942)),
      pickupPoint: LatLng(37.5567, 126.942),
      destination: Place(id: "d", name: "연남동 00 식당", address: "서울", location: LatLng(37.562, 126.925))
    )
    let store = PreparedPickupStore(defaults: defaults)
    var changes = 0
    store.onChange = { changes += 1 }
    store.save(candidate)
    XCTAssertEqual(1, changes)
    XCTAssertEqual(candidate, PreparedPickupStore(defaults: defaults).candidate)

    store.save(nil)
    XCTAssertNil(PreparedPickupStore(defaults: defaults).candidate)
    XCTAssertEqual(2, changes)
  }

  func testVehicle_survivesRestart() {
    let store = VehicleProfileStore(defaults: defaults)
    XCTAssertNil(store.vehicle)
    store.save(MyVehicle(description: "검은색 쏘나타", plateNumber: "34나 5678", driverName: "박운전"))
    XCTAssertEqual("34나 5678", VehicleProfileStore(defaults: defaults).vehicle?.plateNumber)
  }

  func testNavigationApp_startsWithMaps_andSurvivesRestart() {
    let store = NavigationAppStore(defaults: defaults)
    XCTAssertEqual(.appleMaps, store.app)
    store.select(.tmap)
    XCTAssertEqual(.tmap, store.app)
    XCTAssertEqual(.tmap, NavigationAppStore(defaults: defaults).app)
    XCTAssertEqual(["지도", "TMAP"], NavigationApp.allCases.map(\.title))
  }
}
