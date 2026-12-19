import MapKit
import SwiftUI
import WayData
import WayDomain
import WayPassenger

public struct PassengerScreen: View {
  private let link: PassengerLink
  private let notifier: PassengerNotifier
  @State private var session: PassengerSession?
  @Environment(\.scenePhase) private var scenePhase

  public init(link: PassengerLink, notifier: PassengerNotifier) {
    self.link = link
    self.notifier = notifier
  }

  public var body: some View {
    Group {
      if let session {
        PassengerStateView(session: session)
      } else {
        ProgressView("불러오는 중이에요")
      }
    }
    .onAppear {
      if session == nil { notifier.reset() }
      let session = session ?? PassengerSession(client: PassengerClient(link: link), alerts: notifier)
      self.session = session
      if scenePhase == .active { session.start() }
    }
    .onDisappear { session?.stop() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { session?.start() } else if phase == .background { session?.stop() }
    }
    .task { await notifier.prepare() }
  }
}

struct PassengerStateView: View {
  let session: PassengerSession

  var body: some View {
    switch session.state {
    case .loading:
      ProgressView("불러오는 중이에요")
    case .gone:
      ContentUnavailableView("링크를 찾을 수 없어요", systemImage: "link", description: Text(PassengerTexts.gone))
    case .unreachable:
      ContentUnavailableView {
        Label("연결하지 못했어요", systemImage: "wifi.exclamationmark")
      } description: {
        Text(PassengerTexts.unreachable)
      } actions: {
        Button("다시 열기") { session.start() }.buttonStyle(.borderedProminent)
      }
    case .live(let view):
      PassengerLiveView(view: view, countdown: session.countdown)
    }
  }
}

struct PassengerLiveView: View {
  let view: PassengerView
  let countdown: PassengerCountdown

  var body: some View {
    VStack(spacing: 0) {
      if !view.phase.isEnded {
        PassengerMap(view: view)
          .frame(maxHeight: .infinity)
      }
      ScrollView {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          sheet(localNow: Int64(context.date.timeIntervalSince1970 * 1000))
        }
        .padding(20)
      }
      .frame(maxHeight: view.phase.isEnded ? .infinity : 340)
      .background(.background)
    }
  }

  @ViewBuilder private func sheet(localNow: Int64) -> some View {
    let serverNow = localNow + countdown.clockOffsetMillis
    let headline = PassengerTexts.headline(view, now: serverNow)
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(headline.title).font(.title3.bold())
        Text(headline.detail).foregroundStyle(.secondary)
      }
      if view.phase == .arrived, let timer = view.timer {
        let left = countdown.secondsLeft(until: timer.endsAt, localNow: localNow)
        HStack {
          Text("남은 시간")
          Spacer()
          Text(String(format: "%d:%02d", left / 60, left % 60))
            .font(.largeTitle.monospacedDigit().bold())
            .foregroundStyle(left == 0 ? .red : .primary)
        }
        .accessibilityElement(children: .combine)
      }
      if !view.phase.isEnded {
        if let car = view.car, view.phase != .arrived {
          row("남은 거리", "\(distanceText(car.remainingMeters)) · \(PassengerTexts.minutesText(car.remainingSeconds))")
        }
        row("차량", PassengerTexts.vehicleLine(view))
        row("운전자", "\(view.driverName) 님")
        VStack(alignment: .leading, spacing: 2) {
          Text("픽업 위치").font(.footnote).foregroundStyle(.secondary)
          Text(view.pickup.title).font(.body.bold())
          if !view.pickup.detail.isEmpty {
            Text(view.pickup.detail).font(.footnote).foregroundStyle(.secondary)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func row(_ title: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).foregroundStyle(.secondary)
      Spacer()
      Text(value).multilineTextAlignment(.trailing)
    }
  }

  private func distanceText(_ meters: Int) -> String {
    meters < 1_000 ? "\(meters)m" : String(format: "%.1fkm", Double(meters) / 1_000)
  }
}

struct PassengerMap: View {
  let view: PassengerView

  var body: some View {
    Map(initialPosition: .automatic) {
      if let route = view.carRoute, route.count > 1 {
        MapPolyline(coordinates: route.map(\.coordinate)).stroke(.blue, lineWidth: 5)
      }
      if let walk = view.walk?.path, walk.count > 1 {
        MapPolyline(coordinates: walk.map(\.coordinate)).stroke(.green, style: StrokeStyle(lineWidth: 4, dash: [6, 6]))
      }
      Marker("픽업 위치", systemImage: "figure.wave", coordinate: view.pickup.location.coordinate).tint(.orange)
      if let car = view.car?.location {
        Marker(view.vehicle.plateNumber, systemImage: "car.fill", coordinate: car.coordinate).tint(.blue)
      }
      if let me = view.me {
        Annotation("내 위치", coordinate: me.coordinate) {
          Circle().fill(.green).stroke(.white, lineWidth: 3).frame(width: 16, height: 16)
        }
      }
    }
    .mapControls { MapCompass() }
  }
}

extension LatLngDto {
  var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
}
