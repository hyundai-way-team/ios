import WayDomain

@MainActor
public final class ManualBoardingSensor: BoardingSensor {
  public let available: Bool? = false
  public let boardings = EventChannel<Int64>()

  public init() {}
}

public struct OutgoingText: Hashable, Sendable {
  public let passenger: Contact
  public let body: String
  public let link: String

  public init(passenger: Contact, body: String, link: String) {
    self.passenger = passenger
    self.body = body
    self.link = link
  }
}

@MainActor
public protocol MessagePresenter: AnyObject, Sendable {
  func present(_ text: OutgoingText)
}

@MainActor
public final class PhoneMessenger: PassengerMessenger {
  public let pendingDeparture = ValueChannel<OutgoingText?>(nil)
  public private(set) var recorded: [OutgoingText] = []

  private weak var presenter: (any MessagePresenter)?

  public init(presenter: (any MessagePresenter)? = nil) {
    self.presenter = presenter
  }

  public func attach(_ presenter: any MessagePresenter) {
    self.presenter = presenter
  }

  public func send(to passenger: Contact, text: PassengerText) async throws {
    let outgoing = OutgoingText(passenger: passenger, body: PickupTexts.of(text), link: text.link)
    recorded.append(outgoing)
    switch text {
    case .departure:
      pendingDeparture.value = outgoing
      presenter?.present(outgoing)
    case .etaChanged, .arrivingSoon:
      break
    }
  }

  public func departureHandled() {
    pendingDeparture.value = nil
  }
}
