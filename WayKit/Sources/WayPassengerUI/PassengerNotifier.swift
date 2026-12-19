import UserNotifications
import WayPassenger

@MainActor
public final class PassengerNotifier: PassengerAlerting {
  public static let identifier = "way-pickup"

  private var ledger = PassengerAlertLedger()

  public init() {}

  public func prepare() async {
    let center = UNUserNotificationCenter.current()
    guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
  }

  public func alert(_ alert: PassengerTexts.Alert) {
    guard ledger.claim(alert.phase) else { return }
    let content = UNMutableNotificationContent()
    content.title = alert.title
    content.body = alert.body
    content.sound = .default
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil))
  }

  public func presentsRemote(kind: String?) -> Bool {
    ledger.claimRemote(kind: kind)
  }

  public func reset() {
    ledger.reset()
  }
}
