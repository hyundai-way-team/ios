import Foundation
import XCTest
import WayDomain
import WayTmap

final class TmapStubServerTests: XCTestCase {
  private var stub: URL!

  override func setUpWithError() throws {
    let text = ProcessInfo.processInfo.environment["TMAP_STUB_URL"] ?? ""
    try XCTSkipIf(text.isEmpty, "tools/tmap/stub_server.py 를 띄우고 TMAP_STUB_URL 을 주면 돌아요")
    stub = try XCTUnwrap(URL(string: text))
  }

  func testTheClient_worksAgainstTheLocalStub() async throws {
    let tmap = try XCTUnwrap(TmapServices.make(appKey: "test-key", baseURL: stub))
    let from = LatLng(37.557213, 126.958694)
    let to = LatLng(37.5567, 126.942)

    let carAnswer = await tmap.carRoute(from: from, to: to)
    let car = try XCTUnwrap(carAnswer.value)
    XCTAssertGreaterThan(car.path.count, 2)
    XCTAssertEqual(from.latitude, try XCTUnwrap(car.path.first).latitude, accuracy: 1e-6)
    XCTAssertEqual(to.longitude, try XCTUnwrap(car.path.last).longitude, accuracy: 1e-6)
    XCTAssertEqual(201, car.turns.last?.turnType)
    XCTAssertTrue(car.turns.dropLast().allSatisfy { [11, 12, 13].contains($0.turnType) }, "\(car.turns)")
    XCTAssertGreaterThan(car.meters, Int(Geo.distanceMeters(from, to)))

    let totalsAnswer = await tmap.carRoute(from: from, to: to, detail: .totals)
    let totals = try XCTUnwrap(totalsAnswer.value)
    XCTAssertEqual(car.meters, totals.meters)
    XCTAssertEqual([], totals.path)

    let walkAnswer = await tmap.pedestrianRoute(from: to, to: from, startName: "내 위치", endName: "골목 입구")
    let walk = try XCTUnwrap(walkAnswer.value)
    XCTAssertGreaterThan(walk.seconds, car.seconds)

    let sinchonAnswer = await tmap.searchPois("신촌", center: from)
    let sinchon = try XCTUnwrap(sinchonAnswer.value)
    XCTAssertTrue(sinchon.contains { $0.name.contains("신촌") }, "\(sinchon)")
    let elsewhereAnswer = await tmap.searchPois("카페", center: from, count: 5)
    let elsewhere = try XCTUnwrap(elsewhereAnswer.value)
    XCTAssertEqual(5, elsewhere.count)
    XCTAssertTrue(elsewhere.allSatisfy { Geo.distanceMeters(from, $0.location!) < 3_000 })
    let distances = elsewhere.map { Geo.distanceMeters(from, $0.location!) }
    XCTAssertEqual(distances.sorted(), distances, "거리 순으로 와요")

    let busan = LatLng(35.1796, 129.0756)
    let farAnswer = await tmap.searchPois("신촌", center: busan)
    XCTAssertEqual(.empty, farAnswer, "20km 밖의 신촌 장소는 오지 않아요")
    let busanAnswer = await tmap.searchPois("카페", center: busan)
    XCTAssertTrue(try XCTUnwrap(busanAnswer.value).allSatisfy { Geo.distanceMeters(busan, $0.location!) < 3_000 })

    let addressAnswer = await tmap.reverseGeocode(to)
    let address = try XCTUnwrap(addressAnswer.value)
    XCTAssertNotNil(TmapPlaceRepository.description(of: address))
    let abroad = await tmap.reverseGeocode(LatLng(48.85, 2.35))
    XCTAssertEqual(.empty, abroad)
  }

  @MainActor
  func testTheRouteEstimator_getsTheStubRoadLine() async throws {
    let tmap = try XCTUnwrap(TmapServices.make(appKey: "test-key", baseURL: stub))
    let fallback = RecordingEstimator()
    let routes = TmapRouteEstimator(client: tmap, fallback: fallback)
    let from = LatLng(37.557213, 126.958694)
    let to = LatLng(37.5567, 126.942)

    let route = try await routes.estimate(from: from, to: to)
    XCTAssertGreaterThan(route.path.count, 2, "\(route.path)")
    XCTAssertGreaterThan(route.durationSeconds, 0)
    XCTAssertEqual(0, fallback.calls)
  }

  func testTheStub_sometimesFindsTheRoadAddressFarAway_andThePickupTitleThenUsesTheLot() async throws {
    let tmap = try XCTUnwrap(TmapServices.make(appKey: "test-key", baseURL: stub))
    var near = 0
    var far = 0
    for step in 0..<24 {
      let answer = await tmap.reverseGeocode(LatLng(37.5560 + Double(step) * 0.0003, 126.9370))
      let address = try XCTUnwrap(answer.value)
      let title = try XCTUnwrap(TmapPlaceRepository.description(of: address)).title
      let distance = try XCTUnwrap(address.mappingDistance)
      if distance > TmapPlaceRepository.nearbyAddressMeters {
        far += 1
        XCTAssertEqual("\(try XCTUnwrap(address.lot)) 앞", title)
      } else {
        near += 1
        XCTAssertNotEqual("\(address.lot ?? "") 앞", title)
      }
    }
    XCTAssertGreaterThan(near, 0)
    XCTAssertGreaterThan(far, 0)
  }

  func testTheStub_ranksByAccuracyWithoutLookingAtTheCentre_unlessAskedForDistance() async throws {
    let busan = LatLng(35.1796, 129.0756)
    func pois(_ items: [URLQueryItem]) async throws -> (Int, [TmapPoi]) {
      var request = URLRequest(url: stub.appendingPathComponent("tmap/pois").appending(queryItems: [URLQueryItem(name: "searchKeyword", value: "카페")] + items))
      request.setValue("test-key", forHTTPHeaderField: "appKey")
      let (data, response) = try await URLSession.shared.data(for: request)
      return ((response as? HTTPURLResponse)?.statusCode ?? 0, TmapResponses.pois(data).value ?? [])
    }
    let centre = [URLQueryItem(name: "centerLat", value: "35.1796"), URLQueryItem(name: "centerLon", value: "129.0756")]

    let (_, accuracy) = try await pois([URLQueryItem(name: "searchtypCd", value: "A")] + centre)
    XCTAssertFalse(accuracy.isEmpty)
    XCTAssertTrue(accuracy.allSatisfy { Geo.distanceMeters(busan, $0.location!) > 100_000 }, "정확도 순은 중심을 보지 않아요")

    let (_, distance) = try await pois([URLQueryItem(name: "searchtypCd", value: "R"), URLQueryItem(name: "radius", value: "20")] + centre)
    XCTAssertTrue(distance.allSatisfy { Geo.distanceMeters(busan, $0.location!) < 20_000 })

    let (status, _) = try await pois([URLQueryItem(name: "searchtypCd", value: "R")] + centre)
    XCTAssertEqual(400, status, "거리 순은 반경이 있어야 해요")
  }

  func testTheStub_wantsTheKeyHeader() async throws {
    let (data, response) = try await URLSession.shared.data(from: stub.appendingPathComponent("tmap/pois").appending(queryItems: [URLQueryItem(name: "searchKeyword", value: "신촌")]))
    XCTAssertEqual(401, (response as? HTTPURLResponse)?.statusCode)
    XCTAssertEqual("UNAUTHORIZED", TmapErrorBody.parse(data)?.code)
  }
}
