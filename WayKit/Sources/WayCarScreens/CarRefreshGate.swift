import WayDomain

public struct CarRefreshGate: Sendable {
  public static let minIntervalMillis: Int64 = 10_000

  public struct Key: Hashable, Sendable {
    public let phase: PickupPhase
    public let passenger: String
    public let remaining: String?
    public let arrivalMinute: Int64
    public let callOffered: Bool
    public let nextCanceled: Bool
    public let destinationMinute: Int64?

    public init(_ s: PickupState) {
      phase = s.phase
      passenger = CarScreens.passengerLine(s)
      remaining = s.phase == .driving ? CarScreens.remainingText(s) : nil
      arrivalMinute = s.arrivalAtMillis / 60_000
      callOffered = s.callOffered
      nextCanceled = s.nextCanceled
      destinationMinute = s.destinationArrivalAtMillis.map { $0 / 60_000 }
    }
  }

  public enum Decision: Equatable, Sendable {
    case now
    case later(atMillis: Int64)
    case skip
  }

  public private(set) var shown: Key?
  public private(set) var shownAtMillis: Int64?

  public init() {}

  public func decide(_ key: Key, nowMillis: Int64, force: Bool = false) -> Decision {
    guard let shown, let shownAt = shownAtMillis else { return .now }
    if key == shown { return .skip }
    if force || key.phase != shown.phase { return .now }
    let next = shownAt + Self.minIntervalMillis
    return nowMillis >= next ? .now : .later(atMillis: next)
  }

  public mutating func didShow(_ key: Key, atMillis: Int64) {
    shown = key
    shownAtMillis = atMillis
  }

  public mutating func reset() {
    shown = nil
    shownAtMillis = nil
  }
}
