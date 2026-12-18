import SwiftUI
import WayPassenger
import WayPassengerUI

struct PassengerLinkHandler: ViewModifier {
  @State private var link: PassengerLink?
  @State private var notifier = PassengerNotifier()

  func body(content: Content) -> some View {
    content
      .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
        if let url = activity.webpageURL { open(url) }
      }
      .onOpenURL(perform: open)
      .sheet(item: $link) { link in
        NavigationStack {
          PassengerScreen(link: link, notifier: notifier)
            .navigationTitle("동승자 화면")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button("닫기") { self.link = nil }
              }
            }
        }
      }
  }

  private func open(_ url: URL) {
    guard let opened = PassengerLink.parse(url) else { return }
    link = opened
  }
}

extension View {
  func handlesPassengerLinks() -> some View {
    modifier(PassengerLinkHandler())
  }
}
