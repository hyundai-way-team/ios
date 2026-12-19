import Foundation
import XCTest
import WayData
import WayDomain
import WayTestSupport
import WayTmap

enum TmapFixtures {
  static func data(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/tmap"), "\(name).json 이 없어요")
    return try Data(contentsOf: url)
  }

  static let all = [
    "car-route-full",
    "car-route-total-only",
    "pedestrian-route",
    "pois-sinchon",
    "reverse-sinchon",
    "reverse-extended",
    "error-400-2902",
    "error-401-unauthorized",
    "error-403-invalid-key",
    "error-429-quota-exceeded",
    "error-429-throttled",
  ]
}

func seoulMillis(_ text: String) -> Int64 {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = .seoul
  formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
  return Int64(formatter.date(from: text)!.timeIntervalSince1970 * 1000)
}

final class RecordingTransport: TmapTransport, @unchecked Sendable {
  enum Reply {
    case status(Int, Data)
    case failure(URLError.Code)
    case hang
  }

  private let lock = NSLock()
  private var replies: [Reply]
  private var fallbackReply: Reply
  private var recorded: [URLRequest] = []

  init(_ replies: [Reply] = [], otherwise: Reply = .status(204, Data())) {
    self.replies = replies
    fallbackReply = otherwise
  }

  static func fixture(_ name: String, status: Int = 200) throws -> Reply {
    .status(status, try TmapFixtures.data(name))
  }

  static func json(_ text: String, status: Int = 200) -> Reply {
    .status(status, Data(text.utf8))
  }

  var requests: [URLRequest] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }

  var calls: Int { requests.count }

  func queue(_ reply: Reply) {
    lock.lock()
    replies.append(reply)
    lock.unlock()
  }

  private func next(_ request: URLRequest) -> Reply {
    lock.lock()
    defer { lock.unlock() }
    recorded.append(request)
    return replies.isEmpty ? fallbackReply : replies.removeFirst()
  }

  func send(_ request: URLRequest) async throws -> TmapHTTPResponse {
    switch next(request) {
    case .status(let status, let body):
      return TmapHTTPResponse(status: status, body: body)
    case .failure(let code):
      throw URLError(code)
    case .hang:
      try await Task.sleep(nanoseconds: 600_000_000_000)
      throw URLError(.timedOut)
    }
  }
}

final class LogRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [String] = []

  var lines: [String] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }

  func append(_ line: String) {
    lock.lock()
    recorded.append(line)
    lock.unlock()
  }
}

@MainActor
final class FakeLocation: LocationSource {
  var here: LatLng?
  var asked = 0

  init(_ here: LatLng?) {
    self.here = here
  }

  func currentLocation() async -> LatLng? {
    asked += 1
    return here
  }

  func startTracking() {}

  func stopTracking() {}
}

@MainActor
final class RecordingPlaces: PlaceRepository {
  var searched: [String] = []
  var described: [LatLng] = []
  let results: [Place]
  let description: LocationDescription

  init(
    results: [Place] = [Place(id: "mk:1", name: "Apple 지도 장소", address: "서울 마포구", location: LatLng(37.55, 126.93))],
    description: LocationDescription = LocationDescription(title: "Apple 지도 앞", detail: "신촌로 · 노고산동 · 서울특별시")
  ) {
    self.results = results
    self.description = description
  }

  func search(_ query: String) async -> [Place] {
    searched.append(query)
    return results
  }

  func describe(_ location: LatLng) async -> LocationDescription {
    described.append(location)
    return description
  }
}

@MainActor
final class ServerAnswers: CarRouteAPI {
  var answer: ApiState<CarRouteResponse>
  private(set) var asked = 0

  init(_ answer: ApiState<CarRouteResponse>) {
    self.answer = answer
  }

  static func route(meters: Int, seconds: Int) -> ServerAnswers {
    ServerAnswers(.success(CarRouteResponse(meters: meters, seconds: seconds, source: "tmap")))
  }

  static func offline() -> ServerAnswers {
    ServerAnswers(.fail(FailState(code: ApiErrors.networkCode, message: ApiErrors.networkMessage)))
  }

  func carRoute(from: LatLng, to: LatLng) async -> ApiState<CarRouteResponse> {
    asked += 1
    return answer
  }
}

@MainActor
final class RecordingEstimator: RouteEstimator {
  let answer: RoutePreview
  private(set) var calls = 0

  init(_ answer: RoutePreview = RoutePreview(distanceMeters: 1, durationSeconds: 1)) {
    self.answer = answer
  }

  func estimate(from: LatLng, to: LatLng) async throws -> RoutePreview {
    calls += 1
    return answer
  }
}

@MainActor
final class NoHandoff: NavigationHandoff {
  func navigate(to destination: LatLng, name: String) throws {}

  func openDefaultNavigation() throws {}
}

extension URLRequest {
  var bodyText: String { httpBody.map { String(decoding: $0, as: UTF8.self) } ?? "" }

  var queryItems: [String: String] {
    guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
    return Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
  }
}

@MainActor
func waitUntil(_ what: String, timeoutMillis: Int = 2_000, _ condition: () -> Bool) async throws {
  var waited = 0
  while !condition() {
    guard waited < timeoutMillis else {
      XCTFail("\(what) 을 기다리다 그만뒀어요")
      return
    }
    try await Task.sleep(nanoseconds: 1_000_000)
    waited += 1
  }
}
