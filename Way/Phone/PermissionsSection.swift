import CoreLocation
import SwiftUI
import UserNotifications

struct PermissionsSection: View {
  let location: CoreLocationSource
  @State private var notifications: UNAuthorizationStatus = .notDetermined

  var body: some View {
    Section {
      HStack {
        VStack(alignment: .leading) {
          Text("위치")
          Text("남은 시간을 계산하고 동승자에게 차가 오는 모습을 보여 줘요.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Spacer()
        if location.isAuthorized {
          Text("허용됨").foregroundStyle(.secondary)
        } else {
          Button("허용") { location.requestPermission() }
            .disabled(location.authorization == .denied || location.authorization == .restricted)
        }
      }
      HStack {
        VStack(alignment: .leading) {
          Text("알림")
          Text("차 화면에서 출발했을 때 동승자에게 보낼 문자를 알려 드려요.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Spacer()
        if notifications == .notDetermined {
          Button("허용") {
            Task {
              _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
              await refresh()
            }
          }
        } else {
          Text(notifications == .denied ? "꺼짐" : "허용됨").foregroundStyle(.secondary)
        }
      }
    } header: {
      Text("권한")
    } footer: {
      if location.authorization == .denied || notifications == .denied {
        Text("꺼진 권한은 설정 앱의 WAY 에서 켤 수 있어요.")
      }
    }
    .task { await refresh() }
  }

  private func refresh() async {
    notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
  }
}
