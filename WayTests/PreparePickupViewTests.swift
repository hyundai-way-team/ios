import XCTest
@testable import Way
import WayDomain

@MainActor
final class PreparePickupViewTests: XCTestCase {
  private let pin = LatLng(37.5567, 126.942)
  private let car = LatLng(37.557213, 126.958694)

  private func checked(_ path: [LatLng]) -> PreparePickupView.CheckResult {
    .checked(PickupPointCheck(
      point: PickupPoint(location: pin, description: LocationDescription(title: "신촌역 앞", detail: "서울 마포구 신촌로 90"), distanceFromPlaceMeters: nil),
      route: RoutePreview(distanceMeters: 2_536, durationSeconds: 787, path: path),
      arrivalAtMillis: 0,
      restriction: .notFound
    ))
  }

  func testRouteLine_isDrawnOnlyForARoadWithMoreThanTwoPoints() {
    let road = [car, LatLng(37.5572, 126.95), LatLng(37.5567, 126.95), pin]
    XCTAssertEqual(road, PreparePickupView.routeLine(checked(road)))
    XCTAssertNil(PreparePickupView.routeLine(checked([car, pin])), "서버 답과 직선 어림은 두 점이라 선을 긋지 않아요")
    XCTAssertNil(PreparePickupView.routeLine(checked([])))
    XCTAssertNil(PreparePickupView.routeLine(.idle))
    XCTAssertNil(PreparePickupView.routeLine(.checking))
    XCTAssertNil(PreparePickupView.routeLine(.failed("현재 위치를 알 수 없어요")))
  }
}
