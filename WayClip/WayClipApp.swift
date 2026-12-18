import SwiftUI
import UserNotifications
import WayPassenger
import WayPassengerUI

@main
struct WayClipApp: App {
  @UIApplicationDelegateAdaptor(ClipDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup {
      ClipRoot()
    }
  }
}

struct ClipRoot: View {
  @State private var link: PassengerLink?
  @State private var notifier = PassengerNotifier()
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
  }

  private func open(_ url: URL) {
    guard let opened = PassengerLink.parse(url) else { return }
    store.save(opened)
    link = opened
  }
}

final class ClipDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    [.banner, .sound]
  }
}
