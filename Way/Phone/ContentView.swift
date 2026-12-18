import SwiftUI
import WayCarScreens
import WayDomain

struct ContentView: View {
  let model: AppModel
  @State private var preparing = false

  var body: some View {
    NavigationStack {
      List {
        if model.config.demoMode {
          Section {
            Text("데모 모드예요. 서버와 GPS 대신 신촌 예시 데이터와 모의 주행을 써요.")
              .font(.footnote)
          }
        }
        if let pickup = model.pickup {
          ActivePickupSection(
            pickup: pickup,
            canSendLink: model.departureText != nil,
            sendLink: { model.sendDepartureText() },
            cancel: { model.cancelPickup() },
            finish: { model.finishPickup() }
          )
        }
        PreparedSection(candidate: model.prepared.candidate, prepare: { preparing = true }, clear: { model.prepared.save(nil) })
        NavigationAppSection(store: model.navigationApps, tmapInstalled: { model.handoff.tmapInstalled })
        PermissionsSection(location: model.location)
        Section("내 차") {
          NavigationLink {
            VehicleView(store: model.vehicleStore, demoMode: model.config.demoMode)
          } label: {
            LabeledContent("동승자에게 보낼 차 정보", value: model.vehicleStore.vehicle?.plateNumber ?? (model.config.demoMode ? "데모 차량" : "없음"))
          }
        }
        if let message = model.errors.message {
          Section("알림") {
            Text(message).font(.footnote)
            Button("닫기") { model.errors.clear() }
          }
        }
      }
      .navigationTitle("WAY")
      .navigationDestination(isPresented: $preparing) {
        PreparePickupView(model: model, initial: model.prepared.candidate) { preparing = false }
      }
    }
  }
}

private struct ActivePickupSection: View {
  let pickup: PickupState
  let canSendLink: Bool
  let sendLink: () -> Void
  let cancel: () -> Void
  let finish: () -> Void
  @State private var confirmingCancel = false

  var body: some View {
    Section("진행 중인 픽업") {
      LabeledContent("동승자", value: "\(pickup.plan.passenger.callName) 님")
      LabeledContent("단계", value: phaseText)
      LabeledContent("동승자 상태", value: CarScreens.passengerLine(pickup))
      if pickup.phase == .driving {
        LabeledContent("도착 예정", value: TimeText.hhmm(pickup.arrivalAtMillis))
      }
      Button("링크 문자 보내기", systemImage: "message", action: sendLink)
        .disabled(!canSendLink)
      if pickup.isBoarded {
        Button("끝내기", systemImage: "flag.checkered", action: finish)
      } else {
        Button("픽업 취소", systemImage: "xmark.circle", role: .destructive) { confirmingCancel = true }
          .confirmationDialog("\(pickup.plan.passenger.callName) 님 픽업을 취소할까요?", isPresented: $confirmingCancel, titleVisibility: .visible) {
            Button("취소하기", role: .destructive, action: cancel)
            Button("계속하기", role: .cancel) {}
          } message: {
            Text("동승자 링크가 닫히고 위치 추적이 멈춰요.")
          }
      }
    }
  }

  private var phaseText: String {
    switch pickup.phase {
    case .driving: "가는 중"
    case .waiting: "기다리는 중"
    case .boarded: "탑승 완료"
    }
  }
}

private struct PreparedSection: View {
  let candidate: PickupCandidate?
  let prepare: () -> Void
  let clear: () -> Void

  var body: some View {
    Section {
      if let candidate {
        LabeledContent("동승자", value: "\(candidate.passenger.callName) 님")
        LabeledContent("픽업 장소", value: candidate.place?.name ?? "지도에서 고른 위치")
        if let destination = candidate.destination {
          LabeledContent("목적지", value: destination.name)
        }
        Button("바꾸기", action: prepare)
        Button("지우기", role: .destructive, action: clear)
      } else {
        Button("픽업 준비하기", systemImage: "plus", action: prepare)
      }
    } header: {
      Text("준비한 픽업")
    } footer: {
      Text("준비한 픽업은 CarPlay 첫 화면에 보여요. 차에서는 고르고 출발만 누르면 돼요.")
    }
  }
}
