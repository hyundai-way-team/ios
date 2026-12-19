import Observation
import SwiftUI
import UserNotifications
import WayPassenger
import WayPassengerUI

@main
struct WayClipApp: App {
  @UIApplicationDelegateAdaptor(ClipDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup {
      ClipRoot(notifier: delegate.notifier, push: delegate.push)
    }
  }
}

@MainActor
@Observable
final class ClipPush {
  var token: PushToken?
}

struct ClipRoot: View {
  let notifier: PassengerNotifier
  let push: ClipPush
  @State private var link: PassengerLink?
  @State private var registrar = PassengerPushRegistrar()
  @Environment(\.scenePhase) private var scenePhase
  private let store = PassengerLinkStore()

  var body: some View {
    Group {
      if let link {
        PassengerScreen(link: link, notifier: notifier).id(link)
      } else {
        ContentUnavailableView("WAY 픽업", systemImage: "car", description: Text(PassengerTexts.noLink))
      }
    }
    .onAppear {
      guard link == nil else { return }
      #if DEBUG
        if let text = ProcessInfo.processInfo.environment["_XCAppClipURL"], let url = URL(string: text), PassengerLink.parse(url) != nil {
          return open(url)
        }
      #endif
      link = store.load()
    }
    .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
      if let url = activity.webpageURL { open(url) }
    }
    .onOpenURL(perform: open)
    .onChange(of: PushRegistrationKey(link: link, token: push.token, active: scenePhase == .active), initial: true) { _, key in
      guard key.active, let link = key.link, let token = key.token else { return }
      registrar.register(link: link, token: token)
    }
  }

  private func open(_ url: URL) {
    guard let opened = PassengerLink.parse(url) else { return }
    store.save(opened)
    link = opened
  }
}

private struct PushRegistrationKey: Hashable {
  let link: PassengerLink?
  let token: PushToken?
  let active: Bool
}

@MainActor
final class ClipDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  let notifier = PassengerNotifier()
  let push = ClipPush()

  func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()
    return true
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    push.token = PushToken(deviceToken: deviceToken, environment: Self.pushEnvironment)
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    guard notification.request.trigger is UNPushNotificationTrigger else { return [.banner, .sound] }
    let kind = notification.request.content.userInfo["kind"] as? String
    return await notifier.presentsRemote(kind: kind) ? [.banner, .sound] : []
  }

  private static var pushEnvironment: PushEnvironment {
    #if targetEnvironment(simulator)
      .development
    #else
      PushEnvironment.of(provisioningProfile: Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) })
    #endif
  }
}
