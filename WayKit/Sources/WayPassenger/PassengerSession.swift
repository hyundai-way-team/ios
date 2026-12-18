import Foundation
import Observation
import WayDomain

@MainActor
public protocol PassengerAlerting: AnyObject {
  func alert(_ alert: PassengerTexts.Alert)
}

@MainActor
@Observable
public final class PassengerSession {
  public enum State: Hashable, Sendable {
    case loading
    case live(PassengerView)
    case gone
    case unreachable
  }

  public private(set) var state: State = .loading
  public private(set) var clockOffsetMillis: Int64 = 0

  public let link: PassengerLink
  @ObservationIgnored private let client: PassengerClient
  @ObservationIgnored private let clock: any WayClock
  @ObservationIgnored private let alerts: (any PassengerAlerting)?
  @ObservationIgnored private var subscription: Subscription?
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var lastPhase: PassengerView.Phase?
  @ObservationIgnored private var alerted: Set<PassengerView.Phase> = []
  @ObservationIgnored private var opened = false

  public init(client: PassengerClient, clock: any WayClock = SystemClock(), alerts: (any PassengerAlerting)? = nil) {
    link = client.link
    self.client = client
    self.clock = clock
    self.alerts = alerts
  }

  public var view: PassengerView? {
    if case .live(let view) = state { return view }
    return nil
  }

  public var isRunning: Bool { loading != nil || subscription != nil }

  public var countdown: PassengerCountdown { PassengerCountdown(clockOffsetMillis: clockOffsetMillis) }

  public func start() {
    guard !isRunning else { return }
    lastPhase = nil
    loading = Task { [weak self] in
      guard let self else { return }
      let load = await client.load()
      guard !Task.isCancelled else { return }
      loading = nil
      switch load {
      case .gone:
        state = .gone
      case .unreachable:
        if view == nil { state = .unreachable } else { listen() }
      case .view(let view):
        receive(view)
        guard !view.phase.isEnded else { return }
        listen()
        if !opened {
          opened = await client.markOpened()
        }
      }
    }
  }

  public func stop() {
    loading?.cancel()
    loading = nil
    subscription?.cancel()
    subscription = nil
  }

  private func listen() {
    subscription = client.live().observe { [weak self] event in
      guard let self else { return }
      switch event {
      case .view(let view):
        receive(view)
        if view.phase.isEnded { subscription = nil }
      case .gone:
        state = .gone
        subscription = nil
      }
    }
  }

  private func receive(_ view: PassengerView) {
    clockOffsetMillis = view.serverNow - clock.now()
    state = .live(view)
    defer { lastPhase = view.phase }
    guard let previous = lastPhase, previous != view.phase, !alerted.contains(view.phase), let alert = PassengerTexts.alert(for: view) else { return }
    alerted.insert(view.phase)
    alerts?.alert(alert)
  }
}

public struct PassengerCountdown: Hashable, Sendable {
  public let clockOffsetMillis: Int64

  public init(clockOffsetMillis: Int64) {
    self.clockOffsetMillis = clockOffsetMillis
  }

  public func localMillis(serverMillis: Int64) -> Int64 { serverMillis - clockOffsetMillis }

  public func localDate(serverMillis: Int64) -> Date {
    Date(timeIntervalSince1970: Double(localMillis(serverMillis: serverMillis)) / 1000)
  }

  public func secondsLeft(until serverMillis: Int64, localNow: Int64) -> Int {
    let left = localMillis(serverMillis: serverMillis) - localNow
    return left <= 0 ? 0 : Int((left + 999) / 1000)
  }
}
