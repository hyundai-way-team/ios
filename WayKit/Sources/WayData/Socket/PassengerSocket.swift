import Foundation
import WayDomain

public enum SocketEvent: Hashable, Sendable {
  case text(String)
  case closed(code: Int?)
}

@MainActor
public protocol WebSocketConnection: AnyObject, Sendable {
  func next() async -> SocketEvent

  func cancel()
}

@MainActor
public protocol WebSocketTransport: AnyObject, Sendable {
  func connect(_ url: URL) -> any WebSocketConnection
}

@MainActor
public final class PassengerSocket: PassengerUpdates {
  public static let reconnectDelayMillis: Int64 = 2_000
  public static let pickupGoneCode = 1008

  private let serverURL: URL
  private let transport: any WebSocketTransport
  private let clock: any WayClock
  private let reconnectDelayMillis: Int64
  private let decoder = JSONDecoder()

  public init(serverURL: URL, transport: any WebSocketTransport, clock: any WayClock = SystemClock(), reconnectDelayMillis: Int64 = PassengerSocket.reconnectDelayMillis) {
    self.serverURL = serverURL
    self.transport = transport
    self.clock = clock
    self.reconnectDelayMillis = reconnectDelayMillis
  }

  public func passengerUpdates(pickupId: String) -> Feed<PassengerStatusResponse> {
    let url = WayServer.passengerSocketURL(serverURL, pickupId: pickupId)
    return Feed { [transport, clock, reconnectDelayMillis, decoder] emit, _ in
      let task = Task { @MainActor in
        while !Task.isCancelled {
          let connection = transport.connect(url)
          let code = await withTaskCancellationHandler {
            await Self.pump(connection, decoder: decoder, emit: emit)
          } onCancel: {
            Task { @MainActor in connection.cancel() }
          }
          connection.cancel()
          if code == Self.pickupGoneCode || Task.isCancelled { return }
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

  private static func pump(_ connection: any WebSocketConnection, decoder: JSONDecoder, emit: Feed<PassengerStatusResponse>.Emit) async -> Int? {
    while true {
      switch await connection.next() {
      case .text(let text):
        if let status = try? decoder.decode(PassengerStatusResponse.self, from: Data(text.utf8)) {
          if Task.isCancelled { return nil }
          emit(status)
        }
      case .closed(let code):
        return code
      }
    }
  }
}

@MainActor
public final class URLSessionWebSocketTransport: WebSocketTransport {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func connect(_ url: URL) -> any WebSocketConnection {
    let task = session.webSocketTask(with: url)
    task.resume()
    return URLSessionWebSocketConnection(task)
  }
}

@MainActor
final class URLSessionWebSocketConnection: WebSocketConnection {
  private let task: URLSessionWebSocketTask

  init(_ task: URLSessionWebSocketTask) {
    self.task = task
  }

  func next() async -> SocketEvent {
    do {
      switch try await task.receive() {
      case .string(let text): return .text(text)
      case .data(let data): return .text(String(decoding: data, as: UTF8.self))
      @unknown default: return .text("")
      }
    } catch {
      let code = task.closeCode
      return .closed(code: code == .invalid ? nil : code.rawValue)
    }
  }

  func cancel() {
    task.cancel(with: .normalClosure, reason: nil)
  }
}
