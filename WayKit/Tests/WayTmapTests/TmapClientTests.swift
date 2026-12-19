import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport
import WayTmap

@MainActor
final class TmapClientRequestTests: XCTestCase {
  private let car = LatLng(37.557213, 126.958694)
  private let pickup = LatLng(37.5567, 126.942)

  private func client(_ transport: RecordingTransport, baseURL: URL = TmapClient.defaultBaseURL, encoding: TmapRouteBodyEncoding = TmapClient.routeBodyEncoding) -> TmapClient {
    TmapClient(appKey: "test-key", baseURL: baseURL, transport: transport, clock: ManualClock(startMillis: seoulMillis("2026-12-20T10:00:00")), routeBodyEncoding: encoding, log: { _ in })
  }

  private func assertSigned(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual("test-key", request.value(forHTTPHeaderField: "appKey"), file: file, line: line)
    XCTAssertEqual("application/json", request.value(forHTTPHeaderField: "Accept"), file: file, line: line)
    XCTAssertEqual(3.5, request.timeoutInterval, file: file, line: line)
    XCTAssertFalse(request.url?.absoluteString.contains("test-key") ?? true, "키는 주소에 넣지 않고 머리글로만 보내요", file: file, line: line)
  }

  func testCarRoute_postsJsonWithLongitudeAsX_andSevenDecimals() async throws {
    XCTAssertEqual(.json, TmapClient.routeBodyEncoding, "실제 키로 시험하기 전까지는 문서대로 JSON 이에요")
    let transport = RecordingTransport([try RecordingTransport.fixture("car-route-full")])
    _ = await client(transport).carRoute(from: car, to: pickup)

    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertEqual("POST", sent.httpMethod)
    XCTAssertEqual("https://apis.openapi.sk.com/tmap/routes?version=1", sent.url?.absoluteString)
    XCTAssertEqual("application/json", sent.value(forHTTPHeaderField: "Content-Type"))
    assertSigned(sent)
    XCTAssertEqual(
      #"{"startX":126.9586940,"startY":37.5572130,"endX":126.9420000,"endY":37.5567000,"reqCoordType":"WGS84GEO","resCoordType":"WGS84GEO","searchOption":"0","totalValue":"1"}"#,
      sent.bodyText
    )
    let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(sent.httpBody)) as? [String: Any])
    XCTAssertEqual(126.958694, try XCTUnwrap(parsed["startX"] as? Double), accuracy: 1e-9)
  }

  func testCarRouteTotals_canBeSentAsAForm_byFlippingOneSetting() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("car-route-total-only")])
    _ = await client(transport, encoding: .form).carRoute(from: car, to: pickup, detail: .totals)

    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertEqual("application/x-www-form-urlencoded", sent.value(forHTTPHeaderField: "Content-Type"))
    XCTAssertEqual(
      "startX=126.9586940&startY=37.5572130&endX=126.9420000&endY=37.5567000&reqCoordType=WGS84GEO&resCoordType=WGS84GEO&searchOption=0&totalValue=2",
      sent.bodyText
    )
  }

  func testPedestrianRoute_sendsUrlEncodedNames() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("pedestrian-route"), try RecordingTransport.fixture("pedestrian-route")])
    let tmap = client(transport)
    _ = await tmap.pedestrianRoute(from: pickup, to: car, startName: "내 위치", endName: "골목 입구")
    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertEqual("https://apis.openapi.sk.com/tmap/routes/pedestrian?version=1", sent.url?.absoluteString)
    assertSigned(sent)
    let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(sent.httpBody)) as? [String: Any])
    XCTAssertEqual("%EB%82%B4%20%EC%9C%84%EC%B9%98", body["startName"] as? String)
    XCTAssertEqual("%EA%B3%A8%EB%AA%A9%20%EC%9E%85%EA%B5%AC", body["endName"] as? String)

    _ = await client(transport, encoding: .form).pedestrianRoute(from: pickup, to: car, startName: " ", endName: "골목")
    let form = try XCTUnwrap(transport.requests.last).bodyText
    XCTAssertTrue(form.contains("startName=%25EC%25B6%259C%25EB%25B0%259C&"), "빈 이름은 '출발'로 채우고 폼에서는 한 번 더 인코딩해요: \(form)")
  }

  func testPoiSearch_aroundACentre_asksForTheNearestWithinTwentyKilometres() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("pois-sinchon")])
    _ = await client(transport).searchPois(" 신촌역 & 1+1 ", center: LatLng(37.556, 126.9368), count: 8)

    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertEqual("GET", sent.httpMethod)
    XCTAssertNil(sent.httpBody)
    assertSigned(sent)
    XCTAssertEqual(
      "https://apis.openapi.sk.com/tmap/pois?version=1&searchKeyword=%EC%8B%A0%EC%B4%8C%EC%97%AD%20%26%201%2B1&searchType=all"
        + "&searchtypCd=R&radius=20&centerLat=37.5560000&centerLon=126.9368000&count=8&reqCoordType=WGS84GEO&resCoordType=WGS84GEO",
      sent.url?.absoluteString,
      "정확도 순(A)은 중심을 보지 않을 수 있어서 거리 순(R)과 반경으로 내 둘레를 찾아요"
    )
    XCTAssertEqual("신촌역 & 1+1", sent.queryItems["searchKeyword"])
    XCTAssertEqual(20, TmapClient.poiRadiusKm)
  }

  func testPoiSearch_withoutCenter_orKeyword() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("pois-sinchon")])
    let tmap = client(transport)
    _ = await tmap.searchPois("신촌", center: nil)
    XCTAssertNil(transport.requests.first?.queryItems["centerLat"])
    XCTAssertEqual("A", transport.requests.first?.queryItems["searchtypCd"], "위치를 모르면 전국에서 정확도 순으로 찾아요")
    XCTAssertNil(transport.requests.first?.queryItems["radius"])
    XCTAssertEqual("8", transport.requests.first?.queryItems["count"])

    let blank = await tmap.searchPois("   ", center: nil)
    XCTAssertEqual(.empty, blank)
    XCTAssertEqual(1, transport.calls, "빈 검색어는 묻지 않아요")
  }

  func testReverseGeocode_asksForTheA10Address() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("reverse-sinchon")])
    _ = await client(transport, baseURL: URL(string: "http://localhost:8790/")!).reverseGeocode(pickup)

    let sent = try XCTUnwrap(transport.requests.first)
    XCTAssertEqual("GET", sent.httpMethod)
    assertSigned(sent)
    XCTAssertEqual("http://localhost:8790/tmap/geo/reversegeocoding?version=1&lat=37.5567000&lon=126.9420000&coordType=WGS84GEO&addressType=A10", sent.url?.absoluteString)
  }
}

final class TmapFixtureTests: XCTestCase {
  func testEveryFixtureFile_isListed_andDecodes() throws {
    let urls = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures/tmap") ?? []
    XCTAssertEqual(Set(TmapFixtures.all), Set(urls.map { $0.deletingPathExtension().lastPathComponent }), "새 본보기 파일은 목록과 시험에 더해요")

    for name in TmapFixtures.all {
      let data = try TmapFixtures.data(name)
      switch name {
      case let route where route.contains("route"):
        XCTAssertNotNil(TmapResponses.route(data).value, name)
      case "pois-sinchon":
        XCTAssertNotNil(TmapResponses.pois(data).value, name)
      case let address where address.hasPrefix("reverse-"):
        XCTAssertNotNil(TmapResponses.address(data).value, name)
      default:
        let error = try XCTUnwrap(TmapErrorBody.parse(data), name)
        XCTAssertEqual(String(name.dropFirst("error-".count).prefix(3)), error.id, name)
        XCTAssertFalse(error.code.isEmpty, name)
      }
    }
  }

  func testCarRouteFull_givesTotalsPathAndTurns() throws {
    let route = try XCTUnwrap(TmapResponses.route(try TmapFixtures.data("car-route-full")).value)
    XCTAssertEqual(2_536, route.meters)
    XCTAssertEqual(787, route.seconds)
    XCTAssertEqual(
      [
        LatLng(37.56468648536046, 126.98217734415019),
        LatLng(37.56478090999186, 126.98218567722524),
        LatLng(37.56479758221437, 126.98238012895044),
        LatLng(37.56596961744713, 126.98778541668413),
      ],
      route.path,
      "선 조각이 겹치는 점은 한 번만 넣고 [경도, 위도]를 위도·경도로 바꿔요"
    )
    XCTAssertEqual([12, 201], route.turns.map(\.turnType), "출발(200)은 안내가 아니에요")
    XCTAssertEqual([2, 3], route.turns.map(\.pathIndex))
    XCTAssertEqual([.left, .other], route.turns.map(\.kind))
    XCTAssertEqual("좌회전", route.turns.first?.description)
    XCTAssertEqual(RoutePreview(distanceMeters: 2_536, durationSeconds: 787, path: route.path), route.preview)
  }

  func testCarRouteTotalsOnly_hasNoPath() throws {
    let route = try XCTUnwrap(TmapResponses.route(try TmapFixtures.data("car-route-total-only")).value)
    XCTAssertEqual(TmapRoute(meters: 2_536, seconds: 787, path: [], turns: []), route)
  }

  func testPedestrianRoute_usesTheSpPointForTotals() throws {
    let route = try XCTUnwrap(TmapResponses.route(try TmapFixtures.data("pedestrian-route")).value)
    XCTAssertEqual(336, route.meters)
    XCTAssertEqual(302, route.seconds)
    XCTAssertEqual(5, route.path.count)
    XCTAssertEqual([211, 12, 201], route.turns.map(\.turnType))
    XCTAssertEqual([2, 3, 4], route.turns.map(\.pathIndex))
    XCTAssertEqual([.other, .left, .other], route.turns.map(\.kind))
    XCTAssertEqual("도착지", route.turns.last?.road)
  }

  func testPois_useTheEntranceAndFallBackToTheCentre() throws {
    let pois = try XCTUnwrap(TmapResponses.pois(try TmapFixtures.data("pois-sinchon")).value)
    XCTAssertEqual(["신촌역[2호선]", "신촌역[경의중앙선]", "현대백화점 신촌점"], pois.map(\.name))
    XCTAssertEqual(["1135931", "5843211", "187420"], pois.map(\.id))
    XCTAssertEqual("서울 마포구 노고산동 31-10", pois[0].address)
    XCTAssertEqual("서울특별시 마포구 신촌로 90", pois[0].roadAddress)
    XCTAssertEqual(LatLng(37.55519, 126.93694), pois[0].location)
    XCTAssertNil(pois[1].front, "0.0 은 좌표가 없다는 뜻이에요")
    XCTAssertEqual(LatLng(37.55985, 126.9426), pois[1].location)
    XCTAssertEqual("서울 서대문구 대현동 36-1", pois[1].address)
    XCTAssertNil(pois[1].roadAddress)
  }

  func testPoiLotAddress_carriesTheDetailAreaAndTheLotNumber() throws {
    func address(_ fields: String) throws -> String {
      let body = #"{"searchPoiInfo":{"pois":{"poi":[{"id":"1","name":"주차장","frontLat":"37.55","frontLon":"126.92","upperAddrName":"서울","middleAddrName":"마포구","lowerAddrName":"서교동",\#(fields)}]}}}"#
      return try XCTUnwrap(TmapResponses.pois(Data(body.utf8)).value?.first).address
    }
    XCTAssertEqual("서울 마포구 서교동 395-166", try address(#""detailAddrName":"","firstNo":"395","secondNo":"166""#))
    XCTAssertEqual("서울 마포구 서교동 395", try address(#""firstNo":"395","secondNo":"0""#))
    XCTAssertEqual("서울 마포구 서교동 395", try address(#""firstNo":395,"secondNo":"""#))
    XCTAssertEqual("서울 마포구 서교동", try address(#""firstNo":"0","secondNo":"0""#))
    XCTAssertEqual("서울 마포구 서교동 1가 12-3", try address(#""detailAddrName":"1가","firstNo":"12","secondNo":"3""#))
  }

  func testReverseGeocode_readsTheA10Fields() throws {
    let address = try XCTUnwrap(TmapResponses.address(try TmapFixtures.data("reverse-sinchon")).value)
    XCTAssertEqual("신촌빌딩", address.buildingName)
    XCTAssertEqual("신촌로 90", address.road)
    XCTAssertEqual("노고산동 31-10", address.lot)
    XCTAssertEqual("서울특별시 마포구 신촌로 90", address.roadAddress)
    XCTAssertEqual("서울특별시 마포구 노고산동 31-10", address.lotAddress)
    XCTAssertEqual(0, address.mappingDistance)

    let extended = try XCTUnwrap(TmapResponses.address(try TmapFixtures.data("reverse-extended")).value)
    XCTAssertEqual(412, extended.mappingDistance)
    XCTAssertEqual("마포나루길 467", extended.road)
    XCTAssertEqual("망원동 205-1", extended.lot)
  }

  func testNumbers_mayComeAsNumbersOrNumericStrings() throws {
    let route = #"""
    {"type":"FeatureCollection","features":[
      {"type":"Feature","geometry":{"type":"Point","coordinates":["126.9","37.5"]},"properties":{"totalDistance":"1200","totalTime":" 300.4 ","turnType":"200","pointType":"S"}},
      {"type":"Feature","geometry":{"type":"LineString","coordinates":[["126.9","37.5"],[126.91,37.51]]},"properties":{"distance":"1200"}},
      {"type":"Feature","geometry":{"type":"Point","coordinates":[126.91,37.51]},"properties":{"turnType":"13","nextRoadName":"신촌로","pointType":"N"}},
      {"type":"Feature","geometry":null,"properties":null},
      {"oops":true}
    ]}
    """#
    let parsed = try XCTUnwrap(TmapResponses.route(Data(route.utf8)).value)
    XCTAssertEqual(TmapRoute(meters: 1_200, seconds: 300, path: [LatLng(37.5, 126.9), LatLng(37.51, 126.91)], turns: [
      TmapTurn(location: LatLng(37.51, 126.91), pathIndex: 1, turnType: 13, description: "", road: "신촌로"),
    ]), parsed)

    let pois = #"{"searchPoiInfo":{"totalCount":2,"pois":{"poi":[{"id":12345,"name":"숫자 좌표","frontLat":37.5,"frontLon":126.9},{"id":"x","name":""}]}}}"#
    XCTAssertEqual([TmapPoi(id: "12345", name: "숫자 좌표", address: "", roadAddress: nil, front: LatLng(37.5, 126.9), center: nil)], TmapResponses.pois(Data(pois.utf8)).value)
  }

  func testRouteTotals_thatAreNotFiniteOrTooLarge_areParseFailures() {
    for totals in [
      #""totalDistance":"Infinity","totalTime":300"#,
      #""totalDistance":1200,"totalTime":"inf""#,
      #""totalDistance":"1e400","totalTime":300"#,
      #""totalDistance":"NaN","totalTime":300"#,
      #""totalDistance":1e19,"totalTime":300"#,
      #""totalDistance":1200,"totalTime":1e17"#,
      #""totalDistance":5000000,"totalTime":300"#,
      #""totalDistance":1200,"totalTime":864000"#,
    ] {
      let body = #"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"# + totals + #","pointType":"S"}}]}"#
      XCTAssertEqual(.unavailable(.parse), TmapResponses.route(Data(body.utf8)), "앱이 죽지 않고 다른 방법으로 넘어가요: \(totals)")
    }
    let longest = #"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"totalDistance":"4999999","totalTime":863999,"pointType":"S"}}]}"#
    XCTAssertEqual(TmapRoute(meters: 4_999_999, seconds: 863_999, path: [], turns: []), TmapResponses.route(Data(longest.utf8)).value)
  }

  func testCoordinates_thatAreNotFiniteOrOutOfRange_areDropped() throws {
    let body = #"""
    {"type":"FeatureCollection","features":[
      {"type":"Feature","geometry":{"type":"Point","coordinates":[126.9,37.5]},"properties":{"totalDistance":1200,"totalTime":300,"pointType":"S","turnType":200}},
      {"type":"Feature","geometry":{"type":"LineString","coordinates":[[126.9,37.5],["Infinity","37.5"],[126.91,"nan"],[200.0,37.5],[126.91,37.51]]}},
      {"type":"Feature","geometry":{"type":"Point","coordinates":["inf",37.51]},"properties":{"turnType":13}},
      {"type":"Feature","geometry":{"type":"Point","coordinates":[126.91,37.51]},"properties":{"turnType":201}}
    ]}
    """#
    let route = try XCTUnwrap(TmapResponses.route(Data(body.utf8)).value)
    XCTAssertEqual([LatLng(37.5, 126.9), LatLng(37.51, 126.91)], route.path)
    XCTAssertEqual([201], route.turns.map(\.turnType))
  }

  func testTurnTypes_mapToTurnKinds() {
    XCTAssertEqual(.straight, TmapTurn.kind(11))
    XCTAssertEqual(.left, TmapTurn.kind(12))
    XCTAssertEqual(.left, TmapTurn.kind(16))
    XCTAssertEqual(.keepLeft, TmapTurn.kind(17))
    XCTAssertEqual(.right, TmapTurn.kind(13))
    XCTAssertEqual(.right, TmapTurn.kind(19))
    XCTAssertEqual(.keepRight, TmapTurn.kind(18))
    XCTAssertEqual(.uTurn, TmapTurn.kind(14))
    XCTAssertEqual(.other, TmapTurn.kind(201))
    XCTAssertFalse(TmapTurn.isGuidance(5))
    XCTAssertFalse(TmapTurn.isGuidance(200))
    XCTAssertTrue(TmapTurn.isGuidance(201))
  }

  func testBrokenBodies_areParseFailures_andValidEmptyOnesAreEmpty() {
    XCTAssertEqual(.unavailable(.parse), TmapResponses.route(Data("<html>".utf8)))
    XCTAssertEqual(.unavailable(.parse), TmapResponses.route(Data(#"{"type":"FeatureCollection","features":[]}"#.utf8)))
    XCTAssertEqual(.unavailable(.parse), TmapResponses.route(Data(#"{"features":[{"properties":{"totalDistance":-1,"totalTime":3}}]}"#.utf8)))
    XCTAssertEqual(.empty, TmapResponses.pois(Data(#"{"searchPoiInfo":{"totalCount":"0","count":"0","page":"1","pois":{"poi":[]}}}"#.utf8)))
    XCTAssertEqual(.unavailable(.parse), TmapResponses.pois(Data("[]".utf8)))
    XCTAssertEqual(.empty, TmapResponses.address(Data(#"{"addressInfo":{"fullAddress":"","city_do":""}}"#.utf8)))
    XCTAssertEqual(.unavailable(.parse), TmapResponses.address(Data("not json".utf8)))
  }
}

@MainActor
final class TmapClientErrorTests: XCTestCase {
  private let car = LatLng(37.557213, 126.958694)
  private let pickup = LatLng(37.5567, 126.942)
  private var clock: ManualClock!
  private var logs: LogRecorder!

  override func setUp() async throws {
    clock = ManualClock(startMillis: seoulMillis("2026-12-20T23:00:00"))
    logs = LogRecorder()
  }

  private func client(_ transport: RecordingTransport) -> TmapClient {
    let logs = self.logs!
    return TmapClient(appKey: "test-key", transport: transport, clock: clock, log: { logs.append($0) })
  }

  func test204_isNoResult_forEveryApi() async {
    let tmap = client(RecordingTransport(otherwise: .status(204, Data())))
    let route = await tmap.carRoute(from: car, to: pickup)
    let pois = await tmap.searchPois("신촌", center: nil)
    let address = await tmap.reverseGeocode(LatLng(10, 10))
    XCTAssertEqual(.empty, route)
    XCTAssertEqual(.empty, pois)
    XCTAssertEqual(.empty, address)
  }

  func test400_isNoRouteForRoutes_andABadRequestElsewhere() async throws {
    let transport = RecordingTransport(otherwise: try RecordingTransport.fixture("error-400-2902", status: 400))
    let tmap = client(transport)
    let car = await tmap.carRoute(from: car, to: pickup)
    let walk = await tmap.pedestrianRoute(from: pickup, to: self.car, startName: "a", endName: "b")
    let pois = await tmap.searchPois("신촌", center: nil)
    XCTAssertEqual(.noRoute, car)
    XCTAssertEqual(.noRoute, walk)
    XCTAssertEqual(.unavailable(.badRequest), pois)
    let isDisabled = await tmap.isDisabled
    XCTAssertFalse(isDisabled)
  }

  func testRoute400_logsTheTmapCode_andIsRememberedOnlyWhenThereIsNoRoad() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-400-2902", status: 400)], otherwise: try RecordingTransport.fixture("car-route-full"))
    let tmap = client(transport)
    let first = await tmap.carRoute(from: car, to: pickup)
    let again = await tmap.carRoute(from: car, to: pickup)
    XCTAssertEqual(.noRoute, first)
    XCTAssertEqual(.noRoute, again, "길이 없다는 답은 잠깐 기억해요")
    XCTAssertEqual(1, transport.calls)
    XCTAssertEqual(1, logs.lines.count)
    XCTAssertTrue(logs.lines[0].contains("400 2902"), logs.lines[0])
  }

  func testRoute400_forARequestFormatError_isABadRequest_thatIsLoggedAndAskedAgain() async throws {
    XCTAssertEqual(["1100", "1101", "1006", "1007", "9401"], TmapClient.requestFormatErrorCodes)
    for code in TmapClient.requestFormatErrorCodes {
      let logs = LogRecorder()
      let reply = RecordingTransport.json(#"{"error":{"id":"400","category":"tmap","code":"\#(code)","message":"요청 데이터 오류"}}"#, status: 400)
      let transport = RecordingTransport([reply], otherwise: try RecordingTransport.fixture("car-route-full"))
      let tmap = TmapClient(appKey: "test-key", transport: transport, clock: clock, log: { logs.append($0) })
      let rejected = await tmap.carRoute(from: car, to: pickup)
      XCTAssertEqual(.unavailable(.badRequest), rejected, code)
      XCTAssertEqual(1, logs.lines.count, code)
      XCTAssertTrue(logs.lines.first?.contains("400 \(code)") ?? false, "\(code): \(logs.lines)")
      XCTAssertTrue(logs.lines.first?.contains("routeBodyEncoding") ?? false, "\(code): 본문 형식을 바꿀 곳을 알려 줘요")
      XCTAssertFalse(logs.lines.first?.contains("37.5") ?? true, code)

      let retried = await tmap.carRoute(from: car, to: pickup)
      XCTAssertNotNil(retried.value, "\(code): 형식 오류는 기억하지 않아요")
      XCTAssertEqual(2, transport.calls, code)
    }
  }

  func test401And403_turnTheClientOffForTheRestOfTheProcess() async throws {
    for fixture in ["error-401-unauthorized", "error-403-invalid-key"] {
      let status = Int(fixture.dropFirst("error-".count).prefix(3))!
      let transport = RecordingTransport([try RecordingTransport.fixture(fixture, status: status)], otherwise: try RecordingTransport.fixture("pois-sinchon"))
      let tmap = client(transport)
      let first = await tmap.searchPois("신촌", center: nil)
      XCTAssertEqual(.unavailable(.badKey), first, fixture)

      await clock.advance(by: 3 * 86_400_000)
      let pois = await tmap.searchPois("연남동", center: nil)
      let route = await tmap.carRoute(from: car, to: pickup)
      let address = await tmap.reverseGeocode(pickup)
      XCTAssertEqual(.unavailable(.badKey), pois, fixture)
      XCTAssertEqual(.unavailable(.badKey), route, fixture)
      XCTAssertEqual(.unavailable(.badKey), address, fixture)
      XCTAssertEqual(1, transport.calls, "\(fixture): 잘못된 키로는 다시 부르지 않아요")
      let isDisabled = await tmap.isDisabled
      XCTAssertTrue(isDisabled, fixture)
    }
  }

  func test429QuotaExceeded_turnsOnlyThatGroupOff_untilKoreanMidnight() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-429-quota-exceeded", status: 429)], otherwise: try RecordingTransport.fixture("pois-sinchon"))
    let tmap = client(transport)
    let first = await tmap.searchPois("신촌", center: nil)
    XCTAssertEqual(.unavailable(.quota), first)

    await clock.advance(by: 59 * 60_000)
    let stillOff = await tmap.searchPois("연남동", center: nil)
    XCTAssertEqual(.unavailable(.quota), stillOff)
    XCTAssertEqual(1, transport.calls)

    transport.queue(try RecordingTransport.fixture("reverse-sinchon"))
    let address = await tmap.reverseGeocode(pickup)
    XCTAssertNotNil(address.value, "주소 찾기는 따로 세요")
    XCTAssertEqual(2, transport.calls)

    await clock.advance(by: 60_000)
    XCTAssertEqual(seoulMillis("2026-12-21T00:00:00"), clock.now())
    let nextDay = await tmap.searchPois("연남동", center: nil)
    XCTAssertNotNil(nextDay.value, "한국 시간 자정이 지나면 다시 불러요")
    XCTAssertEqual(3, transport.calls)
  }

  func test429Throttled_backsOffForTwoSeconds() async throws {
    let transport = RecordingTransport([try RecordingTransport.fixture("error-429-throttled", status: 429), .status(429, Data())], otherwise: try RecordingTransport.fixture("pois-sinchon"))
    let tmap = client(transport)
    let first = await tmap.searchPois("신촌", center: nil)
    XCTAssertEqual(.unavailable(.throttled), first)

    await clock.advance(by: 1_999)
    let waiting = await tmap.searchPois("신촌", center: nil)
    XCTAssertEqual(.unavailable(.throttled), waiting)
    XCTAssertEqual(1, transport.calls)

    await clock.advance(by: 1)
    let noBody = await tmap.searchPois("신촌", center: nil)
    XCTAssertEqual(.unavailable(.throttled), noBody, "본문 없는 429 도 잠깐 쉬어요")
    XCTAssertEqual(2, transport.calls)

    await clock.advance(by: 2_000)
    let again = await tmap.searchPois("신촌", center: nil)
    XCTAssertNotNil(again.value)
  }

  func testServerAndNetworkFailures_areUnavailable_andNotRemembered() async throws {
    let transport = RecordingTransport([
      .status(500, Data(#"{"error":{"id":"500","category":"tmap","code":"1005","message":"system error"}}"#.utf8)),
      .status(504, Data()),
      .failure(.notConnectedToInternet),
      .failure(.timedOut),
      .status(200, Data("<html>".utf8)),
      .status(404, Data()),
    ], otherwise: try RecordingTransport.fixture("pois-sinchon"))
    let tmap = client(transport)
    var answers: [TmapResult<[TmapPoi]>] = []
    for _ in 0..<6 {
      answers.append(await tmap.searchPois("신촌", center: nil))
    }
    XCTAssertEqual(
      [.unavailable(.server), .unavailable(.server), .unavailable(.network), .unavailable(.timeout), .unavailable(.parse), .unavailable(.badRequest)],
      answers
    )
    let recovered = await tmap.searchPois("신촌", center: nil)
    XCTAssertNotNil(recovered.value, "실패한 답은 기억하지 않아요")
    XCTAssertEqual(7, transport.calls)
  }

  func testASlowAnswer_isGivenUpAfterThreeAndAHalfSeconds() async throws {
    let transport = RecordingTransport([.hang])
    let tmap = client(transport)
    let task = Task { await tmap.carRoute(from: car, to: pickup) }
    try await waitUntil("시간 재기") { clock.pendingSleeps == 1 }

    await clock.advance(by: 3_499)
    XCTAssertEqual(1, clock.pendingSleeps)
    await clock.advance(by: 2)
    let answer = await task.value
    XCTAssertEqual(.unavailable(.timeout), answer)
  }

  func testLogs_neverHoldTheKeyOrCoordinates_andRepeatAtMostOncePerMinute() async throws {
    let transport = RecordingTransport(otherwise: .status(503, Data()))
    let tmap = client(transport)
    _ = await tmap.carRoute(from: car, to: pickup)
    _ = await tmap.carRoute(from: car, to: pickup)
    XCTAssertEqual(1, logs.lines.count)
    await clock.advance(by: 60_000)
    _ = await tmap.carRoute(from: car, to: pickup)
    XCTAssertEqual(2, logs.lines.count)

    transport.queue(try RecordingTransport.fixture("error-403-invalid-key", status: 403))
    _ = await tmap.reverseGeocode(pickup)
    XCTAssertEqual(3, logs.lines.count)
    for line in logs.lines {
      XCTAssertFalse(line.contains("test-key"), line)
      XCTAssertFalse(line.contains("37.5"), line)
      XCTAssertFalse(line.contains("126.9"), line)
    }
    XCTAssertTrue(logs.lines.last?.contains("INVALID_API_KEY") ?? false, logs.lines.last ?? "")
  }
}
