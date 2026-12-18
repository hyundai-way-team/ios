import SwiftUI
import WayData
import WayDomain

struct VehicleView: View {
  let store: VehicleProfileStore
  let demoMode: Bool
  @State private var description = ""
  @State private var plate = ""
  @State private var driver = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Form {
      Section {
        TextField("차 설명 (예: 흰색 아반떼)", text: $description)
        TextField("차 번호 (예: 12가 3456)", text: $plate)
        TextField("운전자 이름", text: $driver)
      } footer: {
        Text("출발 문자에 들어가서 동승자가 차를 알아볼 수 있어요.")
      }
      Button("저장") {
        store.save(MyVehicle(description: trimmed(description), plateNumber: trimmed(plate), driverName: trimmed(driver)))
        dismiss()
      }
      .disabled(trimmed(description).isEmpty || trimmed(plate).isEmpty || trimmed(driver).isEmpty)
    }
    .navigationTitle("내 차")
    .onAppear {
      guard let vehicle = store.vehicle ?? (demoMode ? FixedVehicleProfile.demo : nil) else { return }
      description = vehicle.description
      plate = vehicle.plateNumber
      driver = vehicle.driverName
    }
  }

  private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
