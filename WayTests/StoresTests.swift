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

  private final class StepClock: WayClock, @unchecked Sendable {
    var millis: Int64

    init(_ millis: Int64) {
      self.millis = millis
    }

    func now() -> Int64 { millis }

    @MainActor
    func sleep(milliseconds: Int64) async throws {}
  }

  private let seoyeon = Contact(id: "c1", name: "이서연", phone: "01000001234")
  private let station = Place(id: "tmap:1102539", name: "신촌역[2호선]", address: "서울 마포구 노고산동", location: LatLng(37.5552756, 126.9367251))
  private let campus = Place(id: "tmap:188293", name: "연세대학교 신촌캠퍼스", address: "서울 서대문구 연세로 50", location: LatLng(37.5658, 126.9386))
  private let applePlace = Place(id: "mk:37.562,126.925", name: "연남동 00 식당", address: "서울 마포구 연남동", location: LatLng(37.562, 126.925))
  private let pin = LatLng(37.5554, 126.937)

  func testPreparedTmapPlaces_areUsedForADay_thenOnlyThePinAndOtherPlacesStay() throws {
    let clock = StepClock(1_800_000_000_000)
    let candidate = PickupCandidate(passenger: seoyeon, place: station, pickupPoint: pin, destination: campus)
    PreparedPickupStore(defaults: defaults, clock: clock).save(candidate)

    clock.millis += TmapRetention.keepMillis - 1
    let running = PreparedPickupStore(defaults: defaults, clock: clock)
    XCTAssertEqual(candidate, running.candidate)

    clock.millis += 1
    let expired = PickupCandidate(passenger: seoyeon, place: nil, pickupPoint: pin, destination: nil)
    XCTAssertEqual(expired, running.candidate, "켜 둔 채로 하루가 지나도 TMAP 장소는 쓰지 않아요")
    XCTAssertEqual(expired, PreparedPickupStore(defaults: defaults, clock: clock).candidate)
    let stored = String(decoding: try XCTUnwrap(defaults.data(forKey: PreparedPickupStore.key)), as: UTF8.self)
    XCTAssertFalse(stored.contains("tmap:"))
    XCTAssertFalse(stored.contains("신촌역"))

    let mixed = PickupCandidate(passenger: seoyeon, place: applePlace, pickupPoint: pin, destination: campus)
    PreparedPickupStore(defaults: defaults, clock: clock).save(mixed)
    clock.millis += 30 * TmapRetention.keepMillis
    let later = PreparedPickupStore(defaults: defaults, clock: clock).candidate
    XCTAssertEqual(applePlace, later?.place, "TMAP 이 아닌 장소는 그대로 둬요")
    XCTAssertNil(later?.destination)
  }

  func testSavingAgain_keepsTheTimeATmapPlaceWasFirstSaved() {
    let clock = StepClock(1_800_000_000_000)
    let store = PreparedPickupStore(defaults: defaults, clock: clock)
    store.save(PickupCandidate(passenger: seoyeon, place: station, pickupPoint: pin))

    clock.millis += 20 * 60 * 60 * 1_000
    let minjun = Contact(id: "c2", name: "김민준", phone: "01000005678")
    store.save(PickupCandidate(passenger: minjun, place: station, pickupPoint: pin, destination: applePlace))
    clock.millis += 4 * 60 * 60 * 1_000
    XCTAssertEqual(PickupCandidate(passenger: minjun, place: nil, pickupPoint: pin, destination: applePlace), store.candidate, "동승자만 바꿔 다시 저장해도 TMAP 장소는 처음 저장한 때부터 24시간이에요")

    store.save(PickupCandidate(passenger: minjun, place: station, pickupPoint: pin))
    clock.millis += TmapRetention.keepMillis - 1
    XCTAssertEqual(station, store.candidate?.place, "하루가 지난 뒤 다시 찾아 고른 TMAP 장소는 그때부터 24시간이에요")
  }

  func testPreparedPickupSavedBeforeTheRule_treatsTmapPlacesAsExpired() throws {
    let candidate = PickupCandidate(passenger: seoyeon, place: station, pickupPoint: pin, destination: applePlace)
    defaults.set(try JSONEncoder().encode(candidate), forKey: PreparedPickupStore.key)
    XCTAssertNil(defaults.object(forKey: PreparedPickupStore.savedAtKey))

    let store = PreparedPickupStore(defaults: defaults, clock: StepClock(1_800_000_000_000))
    XCTAssertEqual(PickupCandidate(passenger: seoyeon, place: nil, pickupPoint: pin, destination: applePlace), store.candidate)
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
