import WayDomain

@MainActor
public final class AnnouncementRelay {
  private var subscription: Subscription?

  public init(coordinator: PickupCoordinator, speak: @escaping @MainActor (String) -> Void) {
    subscription = coordinator.effects.subscribe { effect in
      if let announcement = effect.announcement { speak(announcement.text) }
    }
  }

  public func stop() {
    subscription?.cancel()
    subscription = nil
  }
}
