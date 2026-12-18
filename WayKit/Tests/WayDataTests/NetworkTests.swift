import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
  enum Reply {
    case http(status: Int, body: String)
    case failure(URLError.Code)
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var replies: [Reply] = []
  nonisolated(unsafe) private static var recorded: [(request: URLRequest, body: Data?)] = []

  static func reset(_ replies: [Reply]) {
    lock.lock()
    self.replies = replies
    recorded = []
    lock.unlock()
  }

  static var requests: [(request: URLRequest, body: Data?)] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }

  static func session() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: configuration)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.lock.lock()
    Self.recorded.append((request, Self.bodyOf(request)))
    let reply = Self.replies.isEmpty ? .http(status: 204, body: "") : Self.replies.removeFirst()
    Self.lock.unlock()
    switch reply {
    case .http(let status, let body):
      let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(body.utf8))
      client?.urlProtocolDidFinishLoading(self)
    case .failure(let code):
      client?.urlProtocol(self, didFailWithError: URLError(code))
    }
  }

  override func stopLoading() {}

  private static func bodyOf(_ request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4_096)
    while stream.hasBytesAvailable {
      let read = stream.read(&buffer, maxLength: buffer.count)
      if read <= 0 { break }
      data.append(buffer, count: read)
    }
    return data
  }
}

@MainActor
final class WayApiClientTests: XCTestCase {
  private let request = CreatePickupRequest(
    passengerName: "이서연",
    passengerCallName: "서연",
    pickupPoint: LatLngDto(lat: 37.5571, lng: 126.942),
    pickupTitle: "골목 입구 앞",
    pickupDetail: "신촌로 · 도로 북쪽 인도",
    arrivalAtEpochMillis: 1_000,
    vehicleDescription: "흰색 아반떼",
    plateNumber: "12가 3456",
    driverName: "김도윤",
    driverCallName: "도윤"
  )

  private func client(_ replies: [StubURLProtocol.Reply], server: String = "https://way.test") -> WayApiClient {
    StubURLProtocol.reset(replies)
    return WayApiClient(serverURL: URL(string: server)!, session: StubURLProtocol.session())
  }

  private func json(_ data: Data?) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(data)) as? [String: Any])
  }

  func testCreatePickup_postsJsonAndReadsResponse() async throws {
    let api = client([.http(status: 200, body: #"{"pickupId":"p1","shareUrl":"https://way.test/p/t1","unknown":1}"#)])
    let result = await api.createPickup(request)
    XCTAssertEqual(.success(CreatePickupResponse(pickupId: "p1", shareUrl: "https://way.test/p/t1")), result)

    let sent = try XCTUnwrap(StubURLProtocol.requests.first)
    XCTAssertEqual("POST", sent.request.httpMethod)
    XCTAssertEqual("https://way.test/api/pickups", sent.request.url?.absoluteString)
    XCTAssertEqual("application/json", sent.request.value(forHTTPHeaderField: "Content-Type"))
    let body = try json(sent.body)
    XCTAssertEqual("이서연", body["passengerName"] as? String)
    XCTAssertEqual(1_000, body["arrivalAtEpochMillis"] as? Int)
    XCTAssertEqual(37.5571, (body["pickupPoint"] as? [String: Double])?["lat"])
    XCTAssertNil(body["placeName"])
  }

  func testDriverPosts_goToPickupPaths_withContentType_andEmptyReplyIsSuccess() async throws {
    let api = client([.http(status: 204, body: ""), .http(status: 200, body: ""), .http(status: 204, body: ""), .http(status: 204, body: "")], server: "https://way.test/")
    let driver = await api.reportDriver(pickupId: "pk_1", DriverStatusRequest(location: nil, remainingSeconds: 600, remainingMeters: 1_800, arrivalAtEpochMillis: 1_000))
    XCTAssertNotNil(driver.value)
    _ = await api.sendNotification(pickupId: "pk_1", NotificationRequest(type: NotificationType.etaChanged, arrivalAtEpochMillis: 2, previousArrivalAtEpochMillis: 1))
    _ = await api.reportArrival(pickupId: "pk_1", ArrivalRequest(arrivedAtEpochMillis: 3, waitSeconds: 60))
    _ = await api.completePickup(pickupId: "pk_1", CompletePickupRequest(boarded: false, pickupLocationChanges: 0))

    let sent = StubURLProtocol.requests
    XCTAssertEqual(
      ["/api/pickups/pk_1/driver-status", "/api/pickups/pk_1/notifications", "/api/pickups/pk_1/arrival", "/api/pickups/pk_1/complete"],
      sent.map { $0.request.url?.path }
    )
    XCTAssertTrue(sent.allSatisfy { $0.request.httpMethod == "POST" && $0.request.value(forHTTPHeaderField: "Content-Type") == "application/json" })
    XCTAssertNil(try json(sent[0].body)["location"])
    XCTAssertEqual("ETA_CHANGED", try json(sent[1].body)["type"] as? String)
    XCTAssertEqual(1, try json(sent[1].body)["previousArrivalAtEpochMillis"] as? Int)
    XCTAssertEqual(60, try json(sent[2].body)["waitSeconds"] as? Int)
    XCTAssertEqual(["boarded", "pickupLocationChanges"], try json(sent[3].body).keys.sorted())
  }

  func testStopZones_sendsQuery() async throws {
    let api = client([.http(status: 200, body: #"[{"id":"z","name":"n","rule":"r","path":[{"lat":1.0,"lng":2.0}],"radiusMeters":12.0,"days":null,"startMinute":null,"endMinute":null}]"#)])
    let zones = try await api.stopZones(lat: 37.55, lng: 126.94, radiusMeters: 100).get()
    XCTAssertEqual(12.0, zones.first?.radiusMeters)
    let url = try XCTUnwrap(StubURLProtocol.requests.first?.request.url)
    XCTAssertEqual("/api/stop-zones", url.path)
    let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    XCTAssertEqual(["lat": "37.55", "lng": "126.94", "radius": "100"], query)
    XCTAssertEqual("GET", StubURLProtocol.requests.first?.request.httpMethod)
  }

  func testServerError_keepsStatusCodeAndRawBody() async {
    let api = client([.http(status: 404, body: #"{"error":"없는 픽업이거나 링크예요"}"#)])
    let result = await api.reportArrival(pickupId: "nope", ArrivalRequest(arrivedAtEpochMillis: 0, waitSeconds: 60))
    XCTAssertEqual(FailState(code: 404, message: #"{"error":"없는 픽업이거나 링크예요"}"#), result.failState)
  }

  func testServerErrorWithoutBody_usesStatusText() async {
    let api = client([.http(status: 415, body: "")])
    let result = await api.completePickup(pickupId: "p1", CompletePickupRequest(boarded: true, pickupLocationChanges: 0))
    XCTAssertEqual(415, result.failState?.code)
    XCTAssertEqual(HTTPURLResponse.localizedString(forStatusCode: 415), result.failState?.message)
  }

  func testBrokenBody_isMappingFailure() async {
    let api = client([.http(status: 200, body: "{ 깨진")])
    let result = await api.createPickup(request)
    XCTAssertEqual(FailState(code: -2, message: "서버 응답을 읽지 못했어요."), result.failState)
  }

  func testDroppedConnection_isNetworkFailure() async {
    let api = client([.failure(.networkConnectionLost)])
    let result = await api.createPickup(request)
    XCTAssertEqual(FailState(code: -1, message: "네트워크 연결을 확인하고 다시 시도해 주세요."), result.failState)
  }

  func testRepository_turnsServerAnswersIntoDomain() async throws {
    let api = client([.http(status: 200, body: #"{"pickupId":"pk_9","shareUrl":"https://way.test/p/x"}"#), .http(status: 500, body: "")])
    let repo = WayPickupRepository(api: api, updates: DemoWayApi())
    let created = try await repo.create(plan: Fixtures.plan(), arrivalAtMillis: 42).get()
    XCTAssertEqual(CreatedPickup(id: "pk_9", shareUrl: "https://way.test/p/x"), created)
    let body = try json(StubURLProtocol.requests[0].body)
    XCTAssertEqual("신촌 XX 빌라 골목 입구 앞", body["pickupTitle"] as? String)
    XCTAssertEqual("도윤", body["driverCallName"] as? String)
    let failed = await repo.notifyArrivingSoon(pickupId: "pk_9", arrivalAtMillis: 1)
    XCTAssertEqual(500, failed.failState?.code)
  }
}

extension ApiState {
  var failState: FailState? {
    if case .fail(let failState) = self { return failState }
    return nil
  }
}

@MainActor
final class FakeSocketTransport: WebSocketTransport {
  final class Connection: WebSocketConnection {
    private var script: [SocketEvent]
    private var waiting: CheckedContinuation<SocketEvent, Never>?
    private(set) var cancelled = false

    init(_ script: [SocketEvent]) {
      self.script = script
    }

    func next() async -> SocketEvent {
      if !script.isEmpty { return script.removeFirst() }
      if cancelled { return .closed(code: nil) }
      return await withCheckedContinuation { waiting = $0 }
    }

    func cancel() {
      cancelled = true
      waiting?.resume(returning: .closed(code: nil))
      waiting = nil
    }
  }

  private var scripts: [[SocketEvent]]
  private(set) var urls: [URL] = []
  private(set) var connections: [Connection] = []

  init(_ scripts: [[SocketEvent]]) {
    self.scripts = scripts
  }

  func connect(_ url: URL) -> any WebSocketConnection {
    urls.append(url)
    let connection = Connection(scripts.isEmpty ? [] : scripts.removeFirst())
    connections.append(connection)
    return connection
  }
}

@MainActor
final class PassengerSocketTests: XCTestCase {
  private let clock = ManualClock()

  func testPickupGone_endsWithoutReconnecting() async {
    let transport = FakeSocketTransport([[.text(#"{"linkOpened":true,"sharing":"SHARING"}"#), .closed(code: 1008)]])
    let socket = PassengerSocket(serverURL: URL(string: "https://way.test")!, transport: transport, clock: clock)
    var updates: [String] = []
    let subscription = socket.passengerUpdates(pickupId: "p1").observe { updates.append($0.sharing) }
    defer { subscription.cancel() }
    await clock.advance(by: 10_000)
    XCTAssertEqual([SharingWire.sharing], updates)
    XCTAssertEqual(1, transport.urls.count)
    XCTAssertEqual("wss://way.test/api/pickups/p1/passenger", transport.urls.first?.absoluteString)
  }

  func testDroppedSocket_reconnectsAfterTwoSeconds() async {
    let transport = FakeSocketTransport([
      [.text(#"{"linkOpened":true}"#), .closed(code: 1011)],
      [.text("깨진 글"), .text(#"{"linkOpened":true,"sharing":"DECLINED"}"#), .closed(code: 1008)],
    ])
    let socket = PassengerSocket(serverURL: URL(string: "http://localhost:8080/")!, transport: transport, clock: clock)
    var updates: [String] = []
    let subscription = socket.passengerUpdates(pickupId: "p1").observe { updates.append($0.sharing) }
    defer { subscription.cancel() }
    await clock.runCurrent()
    XCTAssertEqual([SharingWire.notYet], updates)
    XCTAssertEqual(1, transport.urls.count)

    await clock.advance(by: 1_999)
    XCTAssertEqual(1, transport.urls.count)
    await clock.advance(by: 2)
    await clock.runCurrent()
    XCTAssertEqual(2, transport.urls.count)
    XCTAssertEqual([SharingWire.notYet, SharingWire.declined], updates)
    XCTAssertEqual("ws://localhost:8080/api/pickups/p1/passenger", transport.urls.last?.absoluteString)
  }

  func testCancel_closesTheSocketAndStopsReconnecting() async {
    let transport = FakeSocketTransport([[.text(#"{"linkOpened":true}"#)]])
    let socket = PassengerSocket(serverURL: URL(string: "https://way.test")!, transport: transport, clock: clock)
    var count = 0
    let subscription = socket.passengerUpdates(pickupId: "p1").observe { _ in count += 1 }
    await clock.runCurrent()
    subscription.cancel()
    await clock.advance(by: 10_000)
    XCTAssertEqual(1, count)
    XCTAssertEqual(1, transport.urls.count)
    XCTAssertEqual(true, transport.connections.first?.cancelled)
  }

  func testRepository_dropsRepeatedStates() async {
    let same = #"{"linkOpened":true,"sharing":"SHARING"}"#
    let transport = FakeSocketTransport([[.text(same), .text(same), .text(#"{"linkOpened":true,"sharing":"SHARING","late":true}"#), .closed(code: 1008)]])
    let socket = PassengerSocket(serverURL: URL(string: "https://way.test")!, transport: transport, clock: clock)
    let repo = WayPickupRepository(api: DemoWayApi(), updates: socket)
    var statuses: [PassengerStatus] = []
    let subscription = repo.passengerStatus(pickupId: "p1").observe { statuses.append($0) }
    defer { subscription.cancel() }
    await clock.runCurrent()
    XCTAssertEqual([false, true], statuses.map(\.late))
  }
}
