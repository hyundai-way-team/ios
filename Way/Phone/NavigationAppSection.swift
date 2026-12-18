import SwiftUI
import WayData

struct NavigationAppSection: View {
  let store: NavigationAppStore
  let tmapInstalled: () -> Bool
  @State private var installed = false
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    Section {
      Picker("길 안내 앱", selection: Binding(get: { store.app }, set: { store.select($0) })) {
        ForEach(NavigationApp.allCases, id: \.self) { app in
          Text(app.title).tag(app)
        }
      }
      if store.app == .tmap && !installed {
        Button("App Store에서 TMAP 받기", systemImage: "arrow.down.app") { openURL(TmapLinks.appStore) }
      }
    } header: {
      Text("길 안내")
    } footer: {
      Text(footer)
    }
    .onAppear { installed = tmapInstalled() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { installed = tmapInstalled() }
    }
  }

  private var footer: String {
    switch (store.app, installed) {
    case (.appleMaps, _): "출발하면 Apple 지도로 픽업 위치까지 안내해요."
    case (.tmap, true): "출발하면 CarPlay 화면에서 TMAP으로 안내해요. TMAP이 열리지 않으면 지도로 바꿔 주세요."
    case (.tmap, false): "TMAP이 없어 지금은 Apple 지도로 안내해요."
    }
  }
}
