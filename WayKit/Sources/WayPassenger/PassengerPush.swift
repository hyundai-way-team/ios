import Foundation
import WayDomain

public enum PushEnvironment: String, Hashable, Sendable {
  case development
  case production

  public static func of(provisioningProfile: Data?) -> PushEnvironment {
    guard let data = provisioningProfile,
      let start = data.range(of: Data("<?xml".utf8)),
      let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
      let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
      let entitlements = plist["Entitlements"] as? [String: Any],
      entitlements["aps-environment"] as? String == PushEnvironment.development.rawValue
    else { return .production }
    return .development
  }
}

public struct PushToken: Hashable, Sendable {
  public let hex: String
  public let environment: PushEnvironment

  public init(deviceToken: Data, environment: PushEnvironment) {
    hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    self.environment = environment
  }
}

public enum PushRegistrationResult: Hashable, Sendable {
  case registered
  case refused
  case failed
}

struct PushRegistration: Encodable {
  let deviceToken: String
  let environment: String
}

public struct PassengerAlertLedger: Hashable, Sendable {
  private var shown: Set<PassengerView.Phase> = []

  public init() {}

  public mutating func claim(_ phase: PassengerView.Phase) -> Bool {
    shown.insert(phase).inserted
  }

  public mutating func claimRemote(kind: String?) -> Bool {
    guard let kind, let phase = PassengerView.Phase(rawValue: kind) else { return true }
    return claim(phase)
  }

  public mutating func reset() {
    shown = []
  }
}

@MainActor
public final class PassengerPushRegistrar {
  public static let retryDelaysMillis: [Int64] = [2_000, 5_000, 10_000, 30_000]

  private struct Key: Hashable {
    let link: PassengerLink
    let token: PushToken
  }

  private let clock: any WayClock
  private let client: (PassengerLink) -> PassengerClient
  private var running: (key: Key, task: Task<Void, Never>)?

  public init(clock: any WayClock = SystemClock(), client: @escaping (PassengerLink) -> PassengerClient = { PassengerClient(link: $0) }) {
    self.clock = clock
    self.client = client
  }

  public var isRegistering: Bool { running != nil }

  public func register(link: PassengerLink, token: PushToken) {
    let key = Key(link: link, token: token)
    if running?.key == key { return }
    running?.task.cancel()
    let client = client(link)
    let task = Task { [weak self, clock] in
      var attempt = 0
      while !Task.isCancelled {
        guard await client.registerPush(token) == .failed, !Task.isCancelled else { break }
        let delay = Self.retryDelaysMillis[min(attempt, Self.retryDelaysMillis.count - 1)]
        attempt += 1
        do {
          try await clock.sleep(milliseconds: delay)
        } catch {
          break
        }
      }
      self?.finish(key)
    }
    running = (key, task)
  }

  private func finish(_ key: Key) {
    if running?.key == key { running = nil }
  }
}
