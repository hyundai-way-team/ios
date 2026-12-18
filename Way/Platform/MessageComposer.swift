import MessageUI
import UIKit
import UserNotifications
import WayData

@MainActor
final class MessageComposer: NSObject, MessagePresenter, MFMessageComposeViewControllerDelegate {
  nonisolated static let kindKey = "way.kind"
  nonisolated static let departureKind = "departure"
  static let departureNotificationId = "way.departure"

  private let messenger: PhoneMessenger
  private let phoneTop: @MainActor () -> UIViewController?
  private let post: @MainActor (UNNotificationRequest) -> Void
  private var openWhenActive = false

  init(
    messenger: PhoneMessenger,
    phoneTop: @escaping @MainActor () -> UIViewController? = { UIApplication.shared.phoneTopViewController },
    post: @escaping @MainActor (UNNotificationRequest) -> Void = { UNUserNotificationCenter.current().add($0) }
  ) {
    self.messenger = messenger
    self.phoneTop = phoneTop
    self.post = post
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(sceneDidActivate(_:)), name: UIScene.didActivateNotification, object: nil)
  }

  func present(_ text: OutgoingText) {
    if let top = phoneTop() {
      presentComposer(text, on: top)
    } else {
      notify(text)
    }
  }

  func notificationOpened(kind: String?) {
    guard kind == Self.departureKind else { return }
    if let top = phoneTop() {
      presentPending(on: top)
    } else {
      openWhenActive = true
    }
  }

  func presentComposer(_ text: OutgoingText) {
    guard let top = phoneTop() else { return }
    presentComposer(text, on: top)
  }

  private func presentComposer(_ text: OutgoingText, on top: UIViewController) {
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

  @objc private func sceneDidActivate(_ notification: Notification) {
    guard openWhenActive, notification.object is UIWindowScene, let top = phoneTop() else { return }
    openWhenActive = false
    presentPending(on: top)
  }

  private func presentPending(on top: UIViewController) {
    if let text = messenger.pendingDeparture.value { presentComposer(text, on: top) }
  }

  private func notify(_ text: OutgoingText) {
    let content = UNMutableNotificationContent()
    content.title = "출발 문자를 보내 주세요"
    content.body = "\(text.passenger.callName) 님에게 실시간 위치 링크를 보내려면 눌러 주세요."
    content.sound = .default
    content.userInfo = [Self.kindKey: Self.departureKind]
    post(UNNotificationRequest(identifier: Self.departureNotificationId, content: content, trigger: nil))
  }
}

extension UIApplication {
  var phoneTopViewController: UIViewController? {
    let scene = connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
