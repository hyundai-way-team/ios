import Foundation
import WayDomain

@MainActor
public protocol WayAPI: AnyObject, Sendable {
  func searchPlaces(query: String) async -> ApiState<[PlaceResponse]>

  func describeLocation(lat: Double, lng: Double) async -> ApiState<LocationDescriptionResponse>

  func stopZones(lat: Double, lng: Double, radiusMeters: Int) async -> ApiState<[StopZoneResponse]>

  func createPickup(_ request: CreatePickupRequest) async -> ApiState<CreatePickupResponse>

  func reportDriver(pickupId: String, _ request: DriverStatusRequest) async -> ApiState<Void>

  func sendNotification(pickupId: String, _ request: NotificationRequest) async -> ApiState<Void>

  func reportArrival(pickupId: String, _ request: ArrivalRequest) async -> ApiState<Void>

  func completePickup(pickupId: String, _ request: CompletePickupRequest) async -> ApiState<Void>
}

@MainActor
public protocol CarRouteAPI: AnyObject, Sendable {
  func carRoute(from: LatLng, to: LatLng) async -> ApiState<CarRouteResponse>
}

@MainActor
public protocol PassengerUpdates: AnyObject, Sendable {
  func passengerUpdates(pickupId: String) -> Feed<PassengerStatusResponse>
}

public enum ApiErrors {
  public static let networkCode = -1
  public static let mappingCode = -2
  public static let networkMessage = "네트워크 연결을 확인하고 다시 시도해 주세요."
  public static let mappingMessage = "서버 응답을 읽지 못했어요."
}

public enum WayServer {
  public static func apiBase(_ serverURL: URL) -> URL {
    var text = serverURL.absoluteString
    while text.hasSuffix("/") { text.removeLast() }
    return URL(string: text + "/api/")!
  }

  public static func passengerSocketURL(_ serverURL: URL, pickupId: String) -> URL {
    var components = URLComponents(url: apiBase(serverURL), resolvingAgainstBaseURL: false)!
    components.scheme = components.scheme == "https" ? "wss" : "ws"
    components.percentEncodedPath += "pickups/\(pathSegment(pickupId))/passenger"
    return components.url!
  }

  static func pathSegment(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? text
  }
}

@MainActor
public final class WayApiClient: WayAPI, CarRouteAPI {
  private let base: URL
  private let session: URLSession
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  public init(serverURL: URL, session: URLSession = WayApiClient.defaultSession()) {
    base = WayServer.apiBase(serverURL)
    self.session = session
  }

  public nonisolated static func defaultSession() -> URLSession {
    let configuration = URLSessionConfiguration.default
    configuration.timeoutIntervalForRequest = 15
    configuration.waitsForConnectivity = false
    return URLSession(configuration: configuration)
  }

  public func searchPlaces(query: String) async -> ApiState<[PlaceResponse]> {
    await get("places", [URLQueryItem(name: "query", value: query)])
  }

  public func describeLocation(lat: Double, lng: Double) async -> ApiState<LocationDescriptionResponse> {
    await get("places/reverse", [URLQueryItem(name: "lat", value: "\(lat)"), URLQueryItem(name: "lng", value: "\(lng)")])
  }

  public func stopZones(lat: Double, lng: Double, radiusMeters: Int) async -> ApiState<[StopZoneResponse]> {
    await get(
      "stop-zones",
      [URLQueryItem(name: "lat", value: "\(lat)"), URLQueryItem(name: "lng", value: "\(lng)"), URLQueryItem(name: "radius", value: "\(radiusMeters)")]
    )
  }

  public func createPickup(_ request: CreatePickupRequest) async -> ApiState<CreatePickupResponse> {
    await post("pickups", request)
  }

  public func reportDriver(pickupId: String, _ request: DriverStatusRequest) async -> ApiState<Void> {
    await postEmpty("pickups/\(WayServer.pathSegment(pickupId))/driver-status", request)
  }

  public func sendNotification(pickupId: String, _ request: NotificationRequest) async -> ApiState<Void> {
    await postEmpty("pickups/\(WayServer.pathSegment(pickupId))/notifications", request)
  }

  public func reportArrival(pickupId: String, _ request: ArrivalRequest) async -> ApiState<Void> {
    await postEmpty("pickups/\(WayServer.pathSegment(pickupId))/arrival", request)
  }

  public func completePickup(pickupId: String, _ request: CompletePickupRequest) async -> ApiState<Void> {
    await postEmpty("pickups/\(WayServer.pathSegment(pickupId))/complete", request)
  }

  public nonisolated static let carRouteTimeout: TimeInterval = 8

  public func carRoute(from: LatLng, to: LatLng) async -> ApiState<CarRouteResponse> {
    let query = [
      URLQueryItem(name: "fromLat", value: "\(from.latitude)"),
      URLQueryItem(name: "fromLng", value: "\(from.longitude)"),
      URLQueryItem(name: "toLat", value: "\(to.latitude)"),
      URLQueryItem(name: "toLng", value: "\(to.longitude)"),
    ]
    var request = URLRequest(url: url("routes/car", query))
    request.httpMethod = "GET"
    request.timeoutInterval = Self.carRouteTimeout
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return await call(request).flatMapDecode(decoder)
  }

  private func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
    var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
    components.percentEncodedPath += path
    if !query.isEmpty { components.queryItems = query }
    return components.url!
  }

  private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem]) async -> ApiState<T> {
    var request = URLRequest(url: url(path, query))
    request.httpMethod = "GET"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return await call(request).flatMapDecode(decoder)
  }

  private func post<Body: Encodable, T: Decodable>(_ path: String, _ body: Body) async -> ApiState<T> {
    guard let request = postRequest(path, body) else { return .fail(FailState(code: ApiErrors.mappingCode, message: ApiErrors.mappingMessage)) }
    return await call(request).flatMapDecode(decoder)
  }

  private func postEmpty<Body: Encodable>(_ path: String, _ body: Body) async -> ApiState<Void> {
    guard let request = postRequest(path, body) else { return .fail(FailState(code: ApiErrors.mappingCode, message: ApiErrors.mappingMessage)) }
    return await call(request).map { _ in () }
  }

  private func postRequest<Body: Encodable>(_ path: String, _ body: Body) -> URLRequest? {
    guard let data = try? encoder.encode(body) else { return nil }
    var request = URLRequest(url: url(path))
    request.httpMethod = "POST"
    request.httpBody = data
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  private func call(_ request: URLRequest) async -> ApiState<Data> {
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      return .fail(FailState(code: ApiErrors.networkCode, message: ApiErrors.networkMessage))
    }
    guard let http = response as? HTTPURLResponse else {
      return .fail(FailState(code: ApiErrors.networkCode, message: ApiErrors.networkMessage))
    }
    guard (200..<300).contains(http.statusCode) else {
      let body = String(decoding: data, as: UTF8.self)
      let message = body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? HTTPURLResponse.localizedString(forStatusCode: http.statusCode) : body
      return .fail(FailState(code: http.statusCode, message: message))
    }
    return .success(data)
  }
}

extension ApiState where T == Data {
  func flatMapDecode<R: Decodable>(_ decoder: JSONDecoder) -> ApiState<R> {
    switch self {
    case .fail(let failState):
      return .fail(failState)
    case .success(let data):
      guard let value = try? decoder.decode(R.self, from: data) else {
        return .fail(FailState(code: ApiErrors.mappingCode, message: ApiErrors.mappingMessage))
      }
      return .success(value)
    }
  }
}
