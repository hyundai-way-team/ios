import SwiftUI
import WayDomain
#if canImport(TMapSDK)
import CoreLocation
@preconcurrency import TMapSDK
import UIKit
#endif

/// 픽업 준비 화면의 TMAP 지도. 핀, 길 선, 눌러서 핀 옮기기, 카메라는 MapKit 지도와 같게 둡니다.
/// 앱은 session.engine 이 .tmap 일 때만 씁니다. SDK 가 없는 빌드에서는 아무것도 그리지 않습니다.
public struct TmapPickupMap: View {
  let session: TmapMapSession
  let pin: LatLng
  let routeLine: [LatLng]?
  let recenter: Int
  let onTap: (LatLng) -> Void

  /// recenter 가 바뀌면 핀을 가운데 두고 400m 를 보여 줍니다. 눌러서 옮길 때는 그대로 둡니다.
  public init(session: TmapMapSession, pin: LatLng, routeLine: [LatLng]?, recenter: Int, onTap: @escaping (LatLng) -> Void) {
    self.session = session
    self.pin = pin
    self.routeLine = routeLine
    self.recenter = recenter
    self.onTap = onTap
  }

  public var body: some View {
    #if canImport(TMapSDK)
    TmapPickupMapView(session: session, pin: pin, routeLine: routeLine, recenter: recenter, onTap: onTap)
    #else
    EmptyView()
    #endif
  }
}

#if canImport(TMapSDK)
private struct TmapPickupMapView: UIViewRepresentable {
  let session: TmapMapSession
  let pin: LatLng
  let routeLine: [LatLng]?
  let recenter: Int
  let onTap: (LatLng) -> Void

  func makeCoordinator() -> TmapPickupMapCoordinator {
    TmapPickupMapCoordinator(load: TmapMapLoad(session: session))
  }

  func makeUIView(context: Context) -> TmapMapContainer {
    let container = TmapMapContainer()
    let coordinator = context.coordinator
    container.map.delegate = coordinator.events
    coordinator.map = container.map
    if let key = session.appKey {
      container.map.setApiKey(key)
      coordinator.load.start()
    }
    return container
  }

  func updateUIView(_ container: TmapMapContainer, context: Context) {
    context.coordinator.onTap = onTap
    context.coordinator.show(pin: pin, routeLine: routeLine, recenter: recenter)
  }

  static func dismantleUIView(_ container: TmapMapContainer, coordinator: TmapPickupMapCoordinator) {
    coordinator.load.stop()
    container.map.delegate = nil
  }
}

/// TMapView 는 frame 을 바꿀 때 안쪽 지도 크기를 맞추므로, SwiftUI 가 정한 크기를 frame 으로 넘겨 줍니다
private final class TmapMapContainer: UIView {
  let map = TMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))

  init() {
    super.init(frame: .zero)
    clipsToBounds = true
    addSubview(map)
  }

  required init?(coder: NSCoder) { nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    if !bounds.isEmpty, map.frame != bounds { map.frame = bounds }
  }
}

@MainActor
private final class TmapPickupMapCoordinator {
  let load: TmapMapLoad
  lazy var events = TmapMapEvents { [weak self] event in self?.handle(event) }
  weak var map: TMapView?
  var onTap: (LatLng) -> Void = { _ in }

  private var pin: LatLng?
  private var routeLine: [LatLng]?
  private var recenter: Int?
  private var marker: TMapMarker?
  private var line: TMapPolyline?
  private var drawnLine: [LatLng]?
  private var centered: Int?

  init(load: TmapMapLoad) {
    self.load = load
  }

  func show(pin: LatLng, routeLine: [LatLng]?, recenter: Int) {
    self.pin = pin
    self.routeLine = routeLine
    self.recenter = recenter
    draw()
  }

  private func handle(_ event: TmapMapEvent) {
    switch event {
    case .loaded:
      load.loaded()
      map?.setTMapLogoPosition(.bottomLeft)
      draw()
    case .authFailed:
      load.authFailed()
    case .tapped(let point):
      onTap(point)
    }
  }

  /// 지도가 뜨기 전에는 SDK 에 아무것도 그리지 않고, 뜬 뒤에 한 번에 그립니다
  private func draw() {
    guard load.isLoaded, let map, let pin else { return }
    if let marker {
      marker.position = coordinate(pin)
    } else {
      let marker = TMapMarker(position: coordinate(pin))
      marker.title = "픽업 위치"
      marker.map = map
      self.marker = marker
    }
    if drawnLine != routeLine {
      line?.map = nil
      line = nil
      if let routeLine {
        let line = TMapPolyline(coordinates: routeLine.map(coordinate))
        line.strokeColor = .systemBlue
        line.strokeWidth = 5
        line.map = map
        self.line = line
      }
      drawnLine = routeLine
    }
    if centered != recenter {
      centered = recenter
      let box = PickupMapCamera.bounds(around: pin)
      map.fitBounds(MapBounds(sw: coordinate(box.southWest), ne: coordinate(box.northEast)))
    }
  }

  private func coordinate(_ point: LatLng) -> CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
  }
}

private enum TmapMapEvent: Sendable {
  case loaded
  case authFailed
  case tapped(LatLng)
}

/// SDK 가 어느 스레드에서 부르든 메인 스레드에서 처리합니다
private final class TmapMapEvents: NSObject, TMapViewDelegate, Sendable {
  private let handle: @MainActor @Sendable (TmapMapEvent) -> Void

  init(handle: @escaping @MainActor @Sendable (TmapMapEvent) -> Void) {
    self.handle = handle
  }

  func mapViewDidFinishLoadingMap() { send(.loaded) }
  func mapView(_ mapView: TMapView, singleTapOnMap location: CLLocationCoordinate2D) { send(.tapped(LatLng(location.latitude, location.longitude))) }
  func SKTMapApikeyFailed(error: NSError?) { send(.authFailed) }

  private func send(_ event: TmapMapEvent) {
    let handle = handle
    if Thread.isMainThread {
      MainActor.assumeIsolated { handle(event) }
    } else {
      Task { @MainActor in handle(event) }
    }
  }
}
#endif
