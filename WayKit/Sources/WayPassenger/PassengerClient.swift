import Foundation
import WayData
import WayDomain

public enum PassengerLoad: Hashable, Sendable {
  case view(PassengerView)
  case gone
  case unreachable
}

public enum PassengerLiveEvent: Hashable, Sendable {
  case view(PassengerView)
  case gone
}

@MainActor
public final class PassengerClient {
  public static let reconnectDelayMillis: Int64 = 2_000
  public static let linkGoneCode = 1008

  public let link: PassengerLink
  private let session: URLSession
  private let transport: any WebSocketTransport
  private let clock: any WayClock
  private let reconnectDelayMillis: Int64
  private let decoder = JSONDecoder()

  public init(
    link: PassengerLink,
    session: URLSession = WayApiClient.defaultSession(),
    transport: any WebSocketTransport = URLSessionWebSocketTransport(),
    clock: any WayClock = SystemClock(),
    reconnectDelayMillis: Int64 = PassengerClient.reconnectDelayMillis
  ) {
    self.link = link
    self.session = session
    self.transport = transport
    self.clock = clock
    self.reconnectDelayMillis = reconnectDelayMillis
  }

  var apiURL: URL {
    WayServer.apiBase(link.server).appendingPathComponent("p").appendingPathComponent(link.token)
  }

  public var liveURL: URL {
    var components = URLComponents(url: apiURL.appendingPathComponent("live"), resolvingAgainstBaseURL: false)!
    components.scheme = components.scheme == "https" ? "wss" : "ws"
    return components.url!
  }

  public func load() async -> PassengerLoad {
    var request = URLRequest(url: apiURL)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return .unreachable }
    if http.statusCode == 404 { return .gone }
    guard (200..<300).contains(http.statusCode), let view = try? decoder.decode(PassengerView.self, from: data) else { return .unreachable }
    return .view(view)
  }

  @discardableResult
  public func markOpened() async -> Bool {
    var request = URLRequest(url: apiURL.appendingPathComponent("open"))
    request.httpMethod = "POST"
    request.httpBody = Data("{}".utf8)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    guard let (_, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return false }
    return (200..<300).contains(http.statusCode)
  }

  @discardableResult
  public func registerPush(_ token: PushToken) async -> PushRegistrationResult {
    var request = URLRequest(url: apiURL.appendingPathComponent("apns"))
    request.httpMethod = "POST"
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    request.httpBody = try? encoder.encode(PushRegistration(deviceToken: token.hex, environment: token.environment.rawValue))
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    guard let (_, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return .failed }
    switch http.statusCode {
    case 200..<300: return .registered
    case 400, 404, 410: return .refused
    default: return .failed
    }
  }

  public func live() -> Feed<PassengerLiveEvent> {
    let url = liveURL
    return Feed { [transport, clock, reconnectDelayMillis, decoder] emit, _ in
      let task = Task { @MainActor in
        while !Task.isCancelled {
          let connection = transport.connect(url)
          let end = await withTaskCancellationHandler {
            await Self.pump(connection, decoder: decoder, emit: emit)
          } onCancel: {
            Task { @MainActor in connection.cancel() }
          }
          connection.cancel()
          if Task.isCancelled { return }
          switch end {
          case .ended:
            return
          case .closed(let code) where code == Self.linkGoneCode:
            emit(.gone)
            return
          case .closed:
            break
          }
          do {
            try await clock.sleep(milliseconds: reconnectDelayMillis)
          } catch {
            return
          }
        }
      }
      return Subscription { task.cancel() }
    }
  }

  private enum End {
    case ended
    case closed(Int?)
  }

  private static func pump(_ connection: any WebSocketConnection, decoder: JSONDecoder, emit: Feed<PassengerLiveEvent>.Emit) async -> End {
    while true {
      switch await connection.next() {
      case .text(let text):
        guard let view = try? decoder.decode(PassengerView.self, from: Data(text.utf8)) else { continue }
        if Task.isCancelled { return .ended }
        emit(.view(view))
        if view.phase.isEnded { return .ended }
      case .closed(let code):
        return .closed(code)
      }
    }
  }
}
