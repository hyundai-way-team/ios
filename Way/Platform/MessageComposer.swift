import MessageUI
import UIKit
import UserNotifications
import WayData

@MainActor
final class MessageComposer: NSObject, MessagePresenter, MFMessageComposeViewControllerDelegate {
  nonisolated static let kindKey = "way.kind"
  nonisolated static let departureKind = "departure"

  private let messenger: PhoneMessenger
  private let isActive: @MainActor () -> Bool
  private var openWhenActive = false

  init(messenger: PhoneMessenger, isActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }) {
    self.messenger = messenger
    self.isActive = isActive
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  func present(_ text: OutgoingText) {
    if isActive() {
      presentComposer(text)
    } else {
      notify(text)
    }
  }

  func notificationOpened(kind: String?) {
    guard kind == Self.departureKind else { return }
    if isActive() {
      presentPending()
    } else {
      openWhenActive = true
    }
  }

  func presentComposer(_ text: OutgoingText) {
    guard let top = UIApplication.shared.topViewController else { return }
    if MFMessageComposeViewController.canSendText() {
      let composer = MFMessageComposeViewController()
      composer.recipients = [String(text.passenger.phone.filter(\.isNumber))]
      composer.body = text.body
      composer.messageComposeDelegate = self
      top.present(composer, animated: true)
    } else {
      let share = UIActivityViewController(activityItems: [text.body], applicationActivities: nil)
      share.completionWithItemsHandler = { [weak self] _, completed, _, _ in
        if completed { self?.messenger.departureHandled() }
      }
      top.present(share, animated: true)
    }
  }

  nonisolated func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
    let sent = result == .sent
    MainActor.assumeIsolated {
      controller.dismiss(animated: true)
      if sent { messenger.departureHandled() }
    }
  }

  @objc private func didBecomeActive() {
    guard openWhenActive else { return }
    openWhenActive = false
    presentPending()
  }

  private func presentPending() {
    if let text = messenger.pendingDeparture.value { presentComposer(text) }
  }

  private func notify(_ text: OutgoingText) {
    let content = UNMutableNotificationContent()
    content.title = "출발 문자를 보내 주세요"
    content.body = "\(text.passenger.callName) 님에게 실시간 위치 링크를 보내려면 눌러 주세요."
    content.sound = .default
    content.userInfo = [Self.kindKey: Self.departureKind]
    let request = UNNotificationRequest(identifier: "way.departure", content: content, trigger: nil)
    UNUserNotificationCenter.current().add(request)
  }
}

extension UIApplication {
  var topViewController: UIViewController? {
    let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
