import Foundation
import WayDomain

public enum CarAction: Hashable, Sendable {
  case start
  case retryCheck
  case arrived
  case boarded
  case cancelPickup
  case confirmCancel
  case keepPickup
  case call
  case continueToDestination
  case finish
}

public enum CarButtonStyle: Hashable, Sendable {
  case normal
  case confirm
  case cancel
  case destructive
}

public struct CarButton: Hashable, Sendable {
  public let title: String
  public let action: CarAction
  public let style: CarButtonStyle

  public init(_ title: String, _ action: CarAction, style: CarButtonStyle = .normal) {
    self.title = title
    self.action = action
    self.style = style
  }
}

public struct CarInfoItem: Hashable, Sendable {
  public let title: String
  public let detail: String

  public init(_ title: String, _ detail: String) {
    self.title = title
    self.detail = detail
  }
}

public struct CarInfoContent: Hashable, Sendable {
  public static let maxButtons = 3

  public let title: String
  public let items: [CarInfoItem]
  public let buttons: [CarButton]

  public init(title: String, items: [CarInfoItem], buttons: [CarButton]) {
    precondition(buttons.count <= Self.maxButtons, "CarPlay 정보 화면은 버튼을 3개까지 둔다")
    self.title = title
    self.items = items
    self.buttons = buttons
  }
}

public enum CarHomeTarget: Hashable, Sendable {
  case candidate(PickupCandidate)
  case activePickup
}

public struct CarListItem: Hashable, Sendable {
  public let id: String
  public let text: String
  public let detail: String?
  public let target: CarHomeTarget

  public init(id: String, text: String, detail: String?, target: CarHomeTarget) {
    self.id = id
    self.text = text
    self.detail = detail
    self.target = target
  }
}

public struct CarListSection: Hashable, Sendable {
  public let title: String
  public let items: [CarListItem]

  public init(title: String, items: [CarListItem]) {
    self.title = title
    self.items = items
  }
}

public struct CarHomeContent: Hashable, Sendable {
  public let title: String
  public let sections: [CarListSection]
  public let emptyTitle: String
  public let emptySubtitle: String

  public init(title: String, sections: [CarListSection], emptyTitle: String, emptySubtitle: String) {
    self.title = title
    self.sections = sections
    self.emptyTitle = emptyTitle
    self.emptySubtitle = emptySubtitle
  }

  public var items: [CarListItem] { sections.flatMap(\.items) }
}

public struct CarAlertContent: Hashable, Sendable {
  public let title: String
  public let buttons: [CarButton]

  public init(title: String, buttons: [CarButton]) {
    self.title = title
    self.buttons = buttons
  }
}
