import Foundation
import WayData
import WayPassenger

final class PassengerStubProtocol: URLProtocol, @unchecked Sendable {
  enum Reply {
    case http(status: Int, body: String)
    case failure(URLError.Code)
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var routes: [String: Reply] = [:]
  nonisolated(unsafe) private static var recorded: [(request: URLRequest, body: Data?)] = []

  static func reset(_ routes: [String: Reply]) {
    lock.lock()
    self.routes = routes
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
    configuration.protocolClasses = [PassengerStubProtocol.self]
    return URLSession(configuration: configuration)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.lock.lock()
    Self.recorded.append((request, Self.bodyOf(request)))
    let reply = Self.routes["\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"] ?? .http(status: 404, body: #"{"message":"없어요"}"#)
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
final class ScriptedSockets: WebSocketTransport {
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

    func push(_ event: SocketEvent) {
      if let waiting {
        self.waiting = nil
        waiting.resume(returning: event)
      } else {
        script.append(event)
      }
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

  init(_ scripts: [[SocketEvent]] = []) {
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
final class RecordedAlerts: PassengerAlerting {
  private(set) var alerts: [PassengerTexts.Alert] = []

  func alert(_ alert: PassengerTexts.Alert) {
    alerts.append(alert)
  }
}

enum Frames {
  static let token = "EqLaTAHxQBNG4s0peA4slA"
  static let link = PassengerLink.parse(URL(string: "https://way.test/p/\(token)")!)!

  static func view(_ phase: PassengerView.Phase, serverNow: Int64? = nil, waitSeconds: Int = 60) throws -> PassengerView {
    var view = try PassengerViewTests.view(phase == .arrived ? "passenger-view-arrived" : "passenger-view-en-route")
    view.phase = phase
    if let serverNow { view.serverNow = serverNow }
    if phase == .arrived, let timer = view.timer {
      view.timer = PassengerView.Timer(startedAt: timer.startedAt, endsAt: timer.startedAt + Int64(waitSeconds) * 1_000, waitSeconds: waitSeconds)
    }
    return view
  }

  static func text(_ phase: PassengerView.Phase, serverNow: Int64? = nil, waitSeconds: Int = 60) throws -> String {
    String(decoding: try JSONEncoder().encode(view(phase, serverNow: serverNow, waitSeconds: waitSeconds)), as: UTF8.self)
  }

  static func event(_ phase: PassengerView.Phase, serverNow: Int64? = nil, waitSeconds: Int = 60) throws -> SocketEvent {
    .text(try text(phase, serverNow: serverNow, waitSeconds: waitSeconds))
  }
}
