import Foundation
import XCTest
import WayDomain
import WayTestSupport
import WayTmap

final class TmapQuotaTests: XCTestCase {
  func testDeviceLimits() {
    XCTAssertEqual([300, 2_000, 2_000], [TmapGroup.routes, .pois, .geocoding].map(\.dailyLimit))
    XCTAssertEqual(30, TmapGroup.routes.burst)
    XCTAssertEqual([60_000, 600_000, 600_000], [TmapGroup.routes, .pois, .geocoding].map(\.cacheMillis))
  }

  func testKoreanDay_changesAtKoreanMidnight() {
    let lastSecond = seoulMillis("2026-12-20T23:59:59")
    let midnight = seoulMillis("2026-12-21T00:00:00")
    XCTAssertEqual(TmapQuota.kstDay(seoulMillis("2026-12-20T00:00:00")), TmapQuota.kstDay(lastSecond))
    XCTAssertEqual(TmapQuota.kstDay(lastSecond) + 1, TmapQuota.kstDay(midnight))
    XCTAssertEqual(0, TmapQuota.kstDay(-TmapQuota.kstOffsetMillis))
    XCTAssertEqual(-1, TmapQuota.kstDay(-TmapQuota.kstOffsetMillis - 1))
  }

  func testDailyLimit_resetsTheNextKoreanDay() {
    var quota = TmapQuota(dailyLimit: 3, burst: 10)
    let night = seoulMillis("2026-12-20T23:00:00")
    XCTAssertEqual([nil, nil, nil, .day], (0..<4).map { _ in quota.take(now: night) })
    XCTAssertEqual(3, quota.usedToday(now: night))
    XCTAssertEqual(.day, quota.take(now: seoulMillis("2026-12-20T23:59:59")))
    XCTAssertNil(quota.take(now: seoulMillis("2026-12-21T00:00:00")))
    XCTAssertEqual(1, quota.usedToday(now: seoulMillis("2026-12-21T00:00:00")))
  }

  func testBurst_refillsEvenlyOverTheDay() {
    var quota = TmapQuota(.routes)
    let start = seoulMillis("2026-12-20T10:00:00")
    XCTAssertTrue((0..<30).allSatisfy { _ in quota.take(now: start) == nil })
    XCTAssertEqual(.burst, quota.take(now: start))
    let oneToken = TmapQuota.dayMillis / 300
    XCTAssertEqual(.burst, quota.take(now: start + oneToken - 1_000))
    XCTAssertNil(quota.take(now: start + oneToken))
    XCTAssertEqual(.burst, quota.take(now: start + oneToken))
    XCTAssertEqual(31, quota.usedToday(now: start + oneToken))
  }

  func testReserve_leavesThatManyInTheBucket_forOtherCalls() {
    var quota = TmapQuota(.routes)
    let start = seoulMillis("2026-12-20T10:00:00")
    XCTAssertTrue((0..<20).allSatisfy { _ in quota.take(now: start, reserve: 10) == nil })
    XCTAssertEqual(.burst, quota.take(now: start, reserve: 10), "통에 10번이 남으면 미리 보기는 묻지 않아요")
    XCTAssertTrue((0..<10).allSatisfy { _ in quota.take(now: start) == nil }, "남겨 둔 10번은 가는 길에 써요")
    XCTAssertEqual(.burst, quota.take(now: start))
    XCTAssertEqual(30, quota.usedToday(now: start))
  }

  func testExhausted_staysOffUntilKoreanMidnight() {
    var quota = TmapQuota(.pois)
    quota.exhaust(now: seoulMillis("2026-12-20T09:00:00"))
    XCTAssertEqual(.day, quota.take(now: seoulMillis("2026-12-20T23:59:59")))
    XCTAssertNil(quota.take(now: seoulMillis("2026-12-21T00:00:00")))
  }

  func testBackoff_isShort() {
    var quota = TmapQuota(.geocoding)
    let now = seoulMillis("2026-12-20T10:00:00")
    quota.backOff(now: now, millis: 2_000)
    XCTAssertEqual(.backoff, quota.take(now: now + 1_999))
    XCTAssertNil(quota.take(now: now + 2_000))
  }
}

final class TtlCacheTests: XCTestCase {
  func testEntries_expireAfterTheirTtl() {
    var cache = TtlCache<String, Int>()
    cache.put(1, for: "a", ttlMillis: 60_000, now: 1_000)
    XCTAssertEqual(1, cache.value(for: "a", now: 60_999))
    XCTAssertNil(cache.value(for: "a", now: 61_000))
    XCTAssertEqual(0, cache.count)
  }

  func testAFullCache_dropsExpiredEntriesFirst_thenTheOldest() {
    XCTAssertEqual(200, TtlCache<String, Int>().maxEntries)
    var cache = TtlCache<String, Int>(maxEntries: 3)
    cache.put(1, for: "short", ttlMillis: 10, now: 0)
    cache.put(2, for: "b", ttlMillis: 1_000, now: 0)
    cache.put(3, for: "c", ttlMillis: 1_000, now: 0)
    cache.put(4, for: "d", ttlMillis: 1_000, now: 20)
    XCTAssertEqual(3, cache.count)
    XCTAssertEqual([2, 3, 4], ["b", "c", "d"].compactMap { cache.value(for: $0, now: 20) })

    cache.put(5, for: "e", ttlMillis: 1_000, now: 30)
    XCTAssertNil(cache.value(for: "b", now: 30), "가장 오래된 것을 지워요")
    XCTAssertEqual([3, 4, 5], ["c", "d", "e"].compactMap { cache.value(for: $0, now: 30) })

    cache.put(6, for: "c", ttlMillis: 1_000, now: 40)
    XCTAssertEqual(3, cache.count, "같은 열쇠는 덮어써요")
    XCTAssertEqual(6, cache.value(for: "c", now: 40))
  }
}

@MainActor
final class TmapClientLimitTests: XCTestCase {
  private let car = LatLng(37.557213, 126.958694)
  private let pickup = LatLng(37.5567, 126.942)
  private var clock: ManualClock!

  override func setUp() async throws {
    clock = ManualClock(startMillis: seoulMillis("2026-12-20T10:00:00"))
  }

  private func client(_ transport: RecordingTransport) -> TmapClient {
    TmapClient(appKey: "test-key", transport: transport, clock: clock, log: { _ in })
  }

  func testRoutes_areRememberedForAMinute_onAFiftyMetreGrid() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-full"))
    let tmap = client(transport)
    let first = await tmap.carRoute(from: car, to: pickup)
    XCTAssertNotNil(first.value)

    let nearby = await tmap.carRoute(from: LatLng(car.latitude - 0.0001, car.longitude - 0.0001), to: pickup)
    XCTAssertEqual(first, nearby)
    XCTAssertEqual(1, transport.calls, "약 50m 안은 같은 물음이에요")

    _ = await tmap.carRoute(from: car, to: pickup, detail: .totals)
    _ = await tmap.carRoute(from: LatLng(car.latitude + 0.001, car.longitude), to: pickup)
    XCTAssertEqual(3, transport.calls)

    await clock.advance(by: 59_999)
    _ = await tmap.carRoute(from: car, to: pickup)
    XCTAssertEqual(3, transport.calls)
    await clock.advance(by: 1)
    _ = await tmap.carRoute(from: car, to: pickup)
    XCTAssertEqual(4, transport.calls)
  }

  func testRoutes_toAMovedPickupPin_areAskedAgain() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-full"))
    let tmap = client(transport)
    _ = await tmap.carRoute(from: car, to: pickup)
    _ = await tmap.carRoute(from: car, to: LatLng(pickup.latitude + 0.00001, pickup.longitude - 0.00001))
    XCTAssertEqual(1, transport.calls, "핀이 1m 남짓 움직인 것은 같은 물음이에요")

    _ = await tmap.carRoute(from: car, to: LatLng(pickup.latitude - 0.0003, pickup.longitude))
    XCTAssertEqual(2, transport.calls, "핀을 33m 옮기면 같은 50m 칸 안이어도 다시 물어요")
    _ = await tmap.carRoute(from: car, to: LatLng(pickup.latitude, pickup.longitude + 0.0001))
    XCTAssertEqual(3, transport.calls, "핀을 9m 옮겨도 다시 물어요")
  }

  func testRoutes_withAnotherSearchOption_areAskedAgain() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-full"))
    let tmap = client(transport)
    _ = await tmap.carRoute(from: car, to: pickup)
    _ = await tmap.carRoute(from: car, to: pickup, searchOption: 10)
    XCTAssertEqual(2, transport.calls, "추천 길과 최단 길은 다른 물음이에요")
    XCTAssertTrue(try XCTUnwrap(transport.requests.last).bodyText.contains(#""searchOption":"10""#))
    _ = await tmap.carRoute(from: car, to: pickup, searchOption: 10)
    XCTAssertEqual(2, transport.calls)
  }

  func testPois_areRememberedForTenMinutes_byQueryAndRoughCentre() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("pois-sinchon"))
    let tmap = client(transport)
    let centre = LatLng(37.5561, 126.9371)
    _ = await tmap.searchPois("신촌", center: centre)
    _ = await tmap.searchPois(" 신촌 ", center: LatLng(37.5589, 126.9389))
    XCTAssertEqual(1, transport.calls, "0.01도 칸 안은 같은 물음이에요")

    _ = await tmap.searchPois("신촌", center: LatLng(37.5761, 126.9371))
    _ = await tmap.searchPois("신촌", center: nil)
    _ = await tmap.searchPois("신촌역", center: centre)
    XCTAssertEqual(4, transport.calls)

    await clock.advance(by: 599_999)
    _ = await tmap.searchPois("신촌", center: centre)
    XCTAssertEqual(4, transport.calls)
    await clock.advance(by: 1)
    _ = await tmap.searchPois("신촌", center: centre)
    XCTAssertEqual(5, transport.calls)
  }

  func testAddresses_areRememberedForTenMinutes_onATenMetreGrid() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("reverse-sinchon"))
    let tmap = client(transport)
    _ = await tmap.reverseGeocode(pickup)
    _ = await tmap.reverseGeocode(LatLng(pickup.latitude + 0.00002, pickup.longitude + 0.00002))
    XCTAssertEqual(1, transport.calls)
    _ = await tmap.reverseGeocode(LatLng(pickup.latitude + 0.0003, pickup.longitude))
    XCTAssertEqual(2, transport.calls, "30m 옮기면 다시 물어요")
    await clock.advance(by: 600_000)
    _ = await tmap.reverseGeocode(pickup)
    XCTAssertEqual(3, transport.calls)
  }

  func testNoResultAnswers_areRememberedToo() async throws {
    let transport = RecordingTransport(otherwise: .status(204, Data()))
    let tmap = client(transport)
    _ = await tmap.searchPois("없는 곳", center: nil)
    _ = await tmap.searchPois("없는 곳", center: nil)
    XCTAssertEqual(1, transport.calls)
  }

  func testRouteBurst_stopsCallsWithoutAskingTmap() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("car-route-total-only"))
    let tmap = client(transport)
    for i in 0..<30 {
      let answer = await tmap.carRoute(from: car, to: LatLng(pickup.latitude, pickup.longitude + Double(i) * 0.01), detail: .totals)
      XCTAssertNotNil(answer.value, "\(i)")
    }
    let refused = await tmap.carRoute(from: car, to: LatLng(37.6, 127.1), detail: .totals)
    XCTAssertEqual(.unavailable(.throttled), refused)
    XCTAssertEqual(30, transport.calls)
    let used = await tmap.usedToday(.routes)
    XCTAssertEqual(30, used)
    let cached = await tmap.carRoute(from: car, to: pickup, detail: .totals)
    XCTAssertNotNil(cached.value, "기억한 답은 몫을 쓰지 않아요")
  }
}
