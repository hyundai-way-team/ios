import MapKit
import SwiftUI
import WayCarScreens
import WayData
import WayDomain
import WayTmap
import WayTmapMap

struct PreparePickupView: View {
  let model: AppModel
  let done: () -> Void

  @State private var passenger: Contact?
  @State private var place: Place?
  @State private var pickupPoint: LatLng?
  @State private var destination: Place?
  @State private var check: CheckResult = .idle
  @State private var camera: MapCameraPosition = .automatic
  @State private var recenters = 0
  @State private var contactPicker = ContactPicker()

  enum CheckResult {
    case idle
    case checking
    case checked(PickupPointCheck)
    case failed(String)
  }

  init(model: AppModel, initial: PickupCandidate?, done: @escaping () -> Void) {
    self.model = model
    self.done = done
    _passenger = State(initialValue: initial?.passenger)
    _place = State(initialValue: initial?.place)
    _pickupPoint = State(initialValue: initial?.pickupPoint)
    _destination = State(initialValue: initial?.destination)
    if let point = initial?.pickupPoint { _camera = State(initialValue: Self.camera(at: point)) }
  }

  var body: some View {
    Form {
      Section("동승자") {
        if let passenger {
          LabeledContent(passenger.name, value: PhoneNumbers.display(passenger.phone))
        }
        Button(passenger == nil ? "연락처에서 고르기" : "다른 사람 고르기", systemImage: "person.crop.circle") {
          contactPicker.present { passenger = $0 }
        }
        if model.config.demoMode {
          Menu("데모 연락처") {
            ForEach(FakeWorld.contacts, id: \.id) { contact in
              Button(contact.name) { passenger = contact }
            }
          }
        }
      }

      Section {
        NavigationLink {
          PlaceSearchView(title: "픽업 장소", places: model.places) { picked in
            place = picked
            movePin(to: picked.location)
          }
        } label: {
          LabeledContent("장소", value: place?.name ?? "고르기")
        }
        if let pickupPoint {
          let routeLine = Self.routeLine(check, fromTmap: model.usesTmapRoutes)
          Group {
            switch model.tmapMap.engine {
            case .tmap:
              TmapPickupMap(session: model.tmapMap, pin: pickupPoint, routeLine: routeLine, recenter: recenters) { tapped in
                movePin(to: tapped, recenter: false)
              }
            case .mapKit:
              MapReader { proxy in
                Map(position: $camera) {
                  if let routeLine {
                    MapPolyline(coordinates: routeLine.map(\.coordinate))
                      .stroke(.blue, lineWidth: 5)
                  }
                  Marker("픽업 위치", coordinate: pickupPoint.coordinate)
                }
                .onTapGesture { screen in
                  if let tapped = proxy.convert(screen, from: .local) {
                    movePin(to: LatLng(tapped.latitude, tapped.longitude), recenter: false)
                  }
                }
              }
            }
          }
          .overlay(alignment: .bottomTrailing) {
            if let attribution = model.tmapAttribution(place: place, point: Self.checkedPoint(check), routeLine: routeLine) {
              Text(attribution)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 4))
                .padding(6)
                .allowsHitTesting(false)
            }
          }
          .frame(height: 220)
          .listRowInsets(EdgeInsets())
        }
        CheckRow(check: check)
      } header: {
        Text("픽업 위치")
      } footer: {
        if pickupPoint != nil {
          Text("지도를 눌러 차를 세울 곳을 옮길 수 있어요. 도착 시각의 정차 금지 구역은 차에서 출발할 때 한 번 더 확인해요.")
        }
      }

      Section("목적지 (선택)") {
        NavigationLink {
          PlaceSearchView(title: "목적지", places: model.places) { destination = $0 }
        } label: {
          LabeledContent("목적지", value: destination?.name ?? "없음")
        }
        if destination != nil {
          Button("목적지 지우기", role: .destructive) { destination = nil }
        }
      }

      if model.needsVehicle {
        Section {
          NavigationLink {
            VehicleView(store: model.vehicleStore, demoMode: model.config.demoMode)
          } label: {
            Label("내 차 정보 저장하기", systemImage: "car")
          }
        } header: {
          Text("내 차")
        } footer: {
          Text("출발 문자에 차 설명과 번호가 들어가요. 내 차 정보를 저장해야 픽업을 준비할 수 있어요.")
        }
      }

      Section {
        Button("준비한 픽업으로 저장") {
          guard let candidate else { return }
          model.prepared.save(candidate)
          done()
        }
        .disabled(candidate == nil || model.needsVehicle)
      }
    }
    .navigationTitle("픽업 준비")
    .task(id: pickupPoint) { await runCheck() }
  }

  private var candidate: PickupCandidate? {
    guard let passenger, let pickupPoint else { return nil }
    return PickupCandidate(passenger: passenger, place: place, pickupPoint: pickupPoint, destination: destination)
  }

  private func movePin(to point: LatLng, recenter: Bool = true) {
    pickupPoint = point
    if recenter {
      camera = Self.camera(at: point)
      recenters += 1
    }
  }

  private func runCheck() async {
    guard let pickupPoint else {
      check = .idle
      return
    }
    check = .checking
    do {
      let result = try await model.checkPoint(pickupPoint, place: place)
      guard !Task.isCancelled else { return }
      check = .checked(result)
    } catch {
      guard !Task.isCancelled else { return }
      check = .failed((error as? NavigatorError) == .noLocation ? "현재 위치를 알 수 없어요. 첫 화면의 권한에서 위치를 허용해 주세요." : error.localizedDescription)
    }
  }

  static func routeLine(_ check: CheckResult, fromTmap: Bool) -> [LatLng]? {
    guard fromTmap, case .checked(let result) = check, result.route.path.count > 2 else { return nil }
    return result.route.path
  }

  static func checkedPoint(_ check: CheckResult) -> PickupPoint? {
    guard case .checked(let result) = check else { return nil }
    return result.point
  }

  private static func camera(at point: LatLng) -> MapCameraPosition {
    .region(MKCoordinateRegion(center: point.coordinate, latitudinalMeters: 400, longitudinalMeters: 400))
  }
}

private struct CheckRow: View {
  let check: PreparePickupView.CheckResult

  var body: some View {
    switch check {
    case .idle:
      EmptyView()
    case .checking:
      HStack {
        ProgressView()
        Text("도착 시간과 정차 가능 여부를 보고 있어요").font(.footnote)
      }
    case .checked(let result):
      VStack(alignment: .leading, spacing: 4) {
        Text(result.point.description.title)
        Text("지금 출발하면 약 \(CarScreens.minutes(result.route.durationSeconds))분 · \(TimeText.hhmm(result.arrivalAtMillis)) 도착")
          .font(.footnote)
          .foregroundStyle(.secondary)
        switch result.restriction {
        case .notFound:
          Label("도착 시각에 정차할 수 있어요", systemImage: "checkmark.circle")
            .font(.footnote)
            .foregroundStyle(.green)
        case .noStopping(let zone):
          Label("\(zone.name) 정차 금지 · \(zone.rule). 핀을 조금 옮겨 주세요.", systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(.orange)
        }
      }
    case .failed(let message):
      Label(message, systemImage: "wifi.exclamationmark")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }
}

extension LatLng {
  var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
