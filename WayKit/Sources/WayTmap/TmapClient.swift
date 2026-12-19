import Foundation
import OSLog
import WayData
import WayDomain

public enum TmapUnavailable: String, Hashable, Sendable {
  case badKey
  case quota
  case throttled
  case network
  case timeout
  case server
  case badRequest
  case parse
}

public enum TmapResult<Value: Sendable>: Sendable {
  case found(Value)
  case empty
  case noRoute
  case unavailable(TmapUnavailable)

  public var value: Value? {
    if case .found(let value) = self { return value }
    return nil
  }
}

extension TmapResult: Equatable where Value: Equatable {}

public enum TmapRouteDetail: Int, Hashable, Sendable {
  case full = 1
  case totals = 2
}

public enum TmapRouteBodyEncoding: Hashable, Sendable {
  case json
  case form
}

public struct TmapHTTPResponse: Sendable {
  public let status: Int
  public let body: Data

  public init(status: Int, body: Data) {
    self.status = status
    self.body = body
  }
}

public protocol TmapTransport: Sendable {
  func send(_ request: URLRequest) async throws -> TmapHTTPResponse
}

public struct URLSessionTmapTransport: TmapTransport {
  private let session: URLSession

  public init(session: URLSession = URLSessionTmapTransport.defaultSession()) {
    self.session = session
  }

  public static func defaultSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = Double(TmapClient.callTimeoutMillis) / 1_000
    configuration.timeoutIntervalForResource = Double(TmapClient.callTimeoutMillis) / 1_000
    configuration.waitsForConnectivity = false
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    return URLSession(configuration: configuration)
  }

  public func send(_ request: URLRequest) async throws -> TmapHTTPResponse {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return TmapHTTPResponse(status: http.statusCode, body: data)
  }
}

public final class TmapClient: Sendable {
  public nonisolated static let defaultBaseURL = URL(string: "https://apis.openapi.sk.com")!
  public nonisolated static let callTimeoutMillis: Int64 = 3_500
  public nonisolated static let throttledBackoffMillis: Int64 = 2_000
  public nonisolated static let logEveryMillis: Int64 = 60_000
  public nonisolated static let routeBodyEncoding: TmapRouteBodyEncoding = .json
  public nonisolated static let requestFormatErrorCodes = ["1100", "1101", "1006", "1007", "9401"]
  public nonisolated static let poiRadiusKm = 20

  public let baseURL: URL
  public let routeBodyEncoding: TmapRouteBodyEncoding

  private let appKey: String
  private let transport: any TmapTransport
  private let clock: any WayClock
  private let callTimeoutMillis: Int64
  private let log: @Sendable (String) -> Void
  private let state = TmapState()

  public init(
    appKey: String,
    baseURL: URL = TmapClient.defaultBaseURL,
    transport: any TmapTransport = URLSessionTmapTransport(),
    clock: any WayClock = SystemClock(),
    callTimeoutMillis: Int64 = TmapClient.callTimeoutMillis,
    routeBodyEncoding: TmapRouteBodyEncoding = TmapClient.routeBodyEncoding,
    log: @escaping @Sendable (String) -> Void = TmapClient.osLog
  ) {
    self.appKey = appKey
    self.baseURL = baseURL
    self.transport = transport
    self.clock = clock
    self.callTimeoutMillis = callTimeoutMillis
    self.routeBodyEncoding = routeBodyEncoding
    self.log = log
  }

  public static let osLog: @Sendable (String) -> Void = { message in
    Logger(subsystem: "com.kscho.way.ios", category: "tmap").notice("\(message, privacy: .public)")
  }

  public var isDisabled: Bool {
    get async { await state.isDisabled }
  }

  public func usedToday(_ group: TmapGroup) async -> Int {
    await state.usedToday(group, now: clock.now())
  }

  public func carRoute(from: LatLng, to: LatLng, detail: TmapRouteDetail = .full, searchOption: Int = 0, reserve: Int = 0) async -> TmapResult<TmapRoute> {
    let fields: [(String, BodyValue)] = [
      ("startX", .number(Self.coordinate(from.longitude))),
      ("startY", .number(Self.coordinate(from.latitude))),
      ("endX", .number(Self.coordinate(to.longitude))),
      ("endY", .number(Self.coordinate(to.latitude))),
      ("reqCoordType", .text("WGS84GEO")),
      ("resCoordType", .text("WGS84GEO")),
      ("searchOption", .text(String(searchOption))),
      ("totalValue", .text(String(detail.rawValue))),
    ]
    return await call(
      .routes,
      key: .car(detail: detail, option: searchOption, cells: TmapCacheKey.routeCells(from: from, to: to)),
      request: routeRequest("/tmap/routes", fields),
      reserve: reserve,
      parse: TmapResponses.route
    )
  }

  public func pedestrianRoute(from: LatLng, to: LatLng, startName: String, endName: String) async -> TmapResult<TmapRoute> {
    let fields: [(String, BodyValue)] = [
      ("startX", .number(Self.coordinate(from.longitude))),
      ("startY", .number(Self.coordinate(from.latitude))),
      ("endX", .number(Self.coordinate(to.longitude))),
      ("endY", .number(Self.coordinate(to.latitude))),
      ("startName", .text(TmapLinks.encode(Self.nonEmpty(startName, or: "출발")))),
      ("endName", .text(TmapLinks.encode(Self.nonEmpty(endName, or: "도착")))),
      ("reqCoordType", .text("WGS84GEO")),
      ("resCoordType", .text("WGS84GEO")),
      ("searchOption", .text("0")),
    ]
    return await call(
      .routes,
      key: .pedestrian(cells: TmapCacheKey.routeCells(from: from, to: to)),
      request: routeRequest("/tmap/routes/pedestrian", fields),
      parse: TmapResponses.route
    )
  }

  public func searchPois(_ keyword: String, center: LatLng?, count: Int = 8) async -> TmapResult<[TmapPoi]> {
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .empty }
    let count = min(max(count, 1), 150)
    var query: [(String, String)] = [
      ("version", "1"),
      ("searchKeyword", trimmed),
      ("searchType", "all"),
    ]
    if let center {
      query += [
        ("searchtypCd", "R"),
        ("radius", String(Self.poiRadiusKm)),
        ("centerLat", Self.coordinate(center.latitude)),
        ("centerLon", Self.coordinate(center.longitude)),
      ]
    } else {
      query.append(("searchtypCd", "A"))
    }
    query += [
      ("count", String(count)),
      ("reqCoordType", "WGS84GEO"),
      ("resCoordType", "WGS84GEO"),
    ]
    return await call(
      .pois,
      key: .pois(keyword: trimmed, center: center.map { TmapCacheKey.cells([$0], grid: TmapCacheKey.poiCenterGridDegrees) }, count: count),
      request: getRequest("/tmap/pois", query),
      parse: TmapResponses.pois
    )
  }

  public func reverseGeocode(_ at: LatLng) async -> TmapResult<TmapAddress> {
    let query: [(String, String)] = [
      ("version", "1"),
      ("lat", Self.coordinate(at.latitude)),
      ("lon", Self.coordinate(at.longitude)),
      ("coordType", "WGS84GEO"),
      ("addressType", "A10"),
    ]
    return await call(
      .geocoding,
      key: .address(cells: TmapCacheKey.cells([at], grid: TmapCacheKey.addressGridDegrees)),
      request: getRequest("/tmap/geo/reversegeocoding", query),
      parse: TmapResponses.address
    )
  }

  enum BodyValue {
    case number(String)
    case text(String)
  }

  static func routeBody(_ fields: [(String, BodyValue)], encoding: TmapRouteBodyEncoding) -> (contentType: String, body: Data) {
    switch encoding {
    case .json:
      let members = fields.map { name, value in
        switch value {
        case .number(let number): "\"\(name)\":\(number)"
        case .text(let text): "\"\(name)\":\"\(jsonEscaped(text))\""
        }
      }
      return ("application/json", Data(("{" + members.joined(separator: ",") + "}").utf8))
    case .form:
      let pairs = fields.map { name, value in
        switch value {
        case .number(let text), .text(let text): "\(TmapLinks.encode(name))=\(TmapLinks.encode(text))"
        }
      }
      return ("application/x-www-form-urlencoded", Data(pairs.joined(separator: "&").utf8))
    }
  }

  private func routeRequest(_ path: String, _ fields: [(String, BodyValue)]) -> URLRequest {
    var request = URLRequest(url: url(path, [("version", "1")]))
    request.httpMethod = "POST"
    let (contentType, body) = Self.routeBody(fields, encoding: routeBodyEncoding)
    request.httpBody = body
    request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    return signed(request)
  }

  private func getRequest(_ path: String, _ query: [(String, String)]) -> URLRequest {
    var request = URLRequest(url: url(path, query))
    request.httpMethod = "GET"
    return signed(request)
  }

  private func signed(_ request: URLRequest) -> URLRequest {
    var request = request
    request.setValue(appKey, forHTTPHeaderField: "appKey")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.timeoutInterval = Double(callTimeoutMillis) / 1_000
    request.cachePolicy = .reloadIgnoringLocalCacheData
    return request
  }

  private func url(_ path: String, _ query: [(String, String)]) -> URL {
    var text = baseURL.absoluteString
    while text.hasSuffix("/") { text.removeLast() }
    let encoded = query.map { "\(TmapLinks.encode($0.0))=\(TmapLinks.encode($0.1))" }.joined(separator: "&")
    return URL(string: text + path + (encoded.isEmpty ? "" : "?" + encoded))!
  }

  private enum Outcome: Sendable {
    case response(TmapHTTPResponse)
    case failed(TmapUnavailable)
    case cancelled
  }

  private func call<V: Sendable>(
    _ group: TmapGroup,
    key: TmapCacheKey,
    request: URLRequest,
    reserve: Int = 0,
    parse: @Sendable (Data) -> TmapResult<V>
  ) async -> TmapResult<V> {
    if await state.isDisabled { return .unavailable(.badKey) }
    if let cached: TmapResult<V> = await state.cached(key, now: clock.now()) { return cached }
    if let refusal = await state.take(group, now: clock.now(), reserve: reserve) {
      switch refusal {
      case .day:
        await warn(group, "day", "\(group.label) 오늘 몫(이 기기 \(group.dailyLimit)번 또는 TMAP 무료량)을 다 썼어요. 한국 시간 자정까지 다른 방법으로 찾아요")
        return .unavailable(.quota)
      case .burst:
        await warn(group, "burst", "\(group.label)을 짧은 사이에 많이 불러 잠시 다른 방법으로 찾아요")
        return .unavailable(.throttled)
      case .backoff:
        return .unavailable(.throttled)
      }
    }

    let result: TmapResult<V>
    switch await send(request) {
    case .cancelled:
      return .unavailable(.network)
    case .failed(let why):
      await warn(group, why.rawValue, "\(group.label) \(why == .timeout ? "시간 초과" : "연결 실패"). 다른 방법으로 찾아요")
      return .unavailable(why)
    case .response(let response):
      result = await classify(group, response, parse: parse)
    }
    if case .unavailable = result { return result }
    await state.remember(result, for: key, ttlMillis: group.cacheMillis, now: clock.now())
    return result
  }

  private func classify<V: Sendable>(_ group: TmapGroup, _ response: TmapHTTPResponse, parse: (Data) -> TmapResult<V>) async -> TmapResult<V> {
    let status = response.status
    switch status {
    case 200:
      let parsed = parse(response.body)
      if case .unavailable(.parse) = parsed {
        await warn(group, "parse", "\(group.label) 응답을 읽지 못했어요")
      }
      return parsed
    case 201..<300:
      return status == 204 || response.body.isEmpty ? .empty : parse(response.body)
    case 401, 403:
      await state.disable()
      let code = TmapErrorBody.parse(response.body)?.code ?? ""
      await warn(group, "key", "\(group.label) \(status) \(code). 앱 키와 TMAP 상품(Free) 구매를 확인해 주세요. 앱을 다시 켤 때까지 TMAP을 부르지 않아요")
      return .unavailable(.badKey)
    case 429:
      let now = clock.now()
      if TmapErrorBody.parse(response.body)?.code == "QUOTA_EXCEEDED" {
        await state.exhaust(group, now: now)
        await warn(group, "quota", "\(group.label) 429 QUOTA_EXCEEDED. 오늘 TMAP 무료량을 다 써서 한국 시간 자정까지 다른 방법으로 찾아요")
        return .unavailable(.quota)
      }
      await state.backOff(group, now: now, millis: Self.throttledBackoffMillis)
      await warn(group, "throttled", "\(group.label) 429. 잠시 쉬었다가 다시 불러요")
      return .unavailable(.throttled)
    case 400 where group == .routes:
      let code = TmapErrorBody.parse(response.body)?.code ?? ""
      if Self.requestFormatErrorCodes.contains(code) {
        await warn(group, "bad-request", "\(group.label) 400 \(code). 요청 형식이 맞지 않아요. 경로 본문 형식(TmapClient.routeBodyEncoding, 지금 \(routeBodyEncoding))을 확인해 주세요")
        return .unavailable(.badRequest)
      }
      await warn(group, "no-route", "\(group.label) 400 \(code). 길이 없다는 답이라 다른 방법으로 찾아요")
      return .noRoute
    case 400..<500:
      let code = TmapErrorBody.parse(response.body)?.code ?? ""
      await warn(group, "bad-request", "\(group.label) \(status) \(code)")
      return .unavailable(.badRequest)
    default:
      await warn(group, "server", "\(group.label) \(status)")
      return .unavailable(.server)
    }
  }

  private func send(_ request: URLRequest) async -> Outcome {
    let transport = self.transport
    let clock = self.clock
    let timeout = callTimeoutMillis
    return await withTaskGroup(of: Outcome?.self) { group in
      group.addTask {
        do {
          return .response(try await transport.send(request))
        } catch is CancellationError {
          return .cancelled
        } catch let error as URLError {
          switch error.code {
          case .cancelled: return .cancelled
          case .timedOut: return .failed(.timeout)
          default: return .failed(.network)
          }
        } catch {
          return .failed(.network)
        }
      }
      group.addTask {
        do {
          try await clock.sleep(milliseconds: timeout)
          return .failed(.timeout)
        } catch {
          return nil
        }
      }
      var outcome: Outcome = .cancelled
      while let next = await group.next() {
        if let next {
          outcome = next
          break
        }
      }
      group.cancelAll()
      return Task.isCancelled ? .cancelled : outcome
    }
  }

  private func warn(_ group: TmapGroup, _ reason: String, _ message: String) async {
    guard await state.shouldLog("\(group.rawValue).\(reason)", now: clock.now(), everyMillis: Self.logEveryMillis) else { return }
    log(message)
  }

  static func coordinate(_ value: Double) -> String {
    String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func nonEmpty(_ text: String, or fallback: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
  }

  private static func jsonEscaped(_ text: String) -> String {
    var out = ""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\"": out += "\\\""
      case "\\": out += "\\\\"
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      default:
        if scalar.value < 0x20 {
          out += String(format: "\\u%04x", scalar.value)
        } else {
          out.unicodeScalars.append(scalar)
        }
      }
    }
    return out
  }
}
