import CoreLocation
import Observation
import WayData
import WayDomain

@MainActor
@Observable
final class CoreLocationSource: NSObject, LocationSource, CLLocationManagerDelegate {
  static let freshSeconds: TimeInterval = 15
  static let waitMillis: UInt64 = 3_000

  private(set) var authorization: CLAuthorizationStatus

  @ObservationIgnored private let manager = CLLocationManager()
  @ObservationIgnored private var latest: (location: LatLng, at: Date)?
  @ObservationIgnored private var waiters: [CheckedContinuation<LatLng?, Never>] = []
  @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?

  override init() {
    authorization = manager.authorizationStatus
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.activityType = .automotiveNavigation
  }

  var isAuthorized: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }

  func requestPermission() {
    manager.requestWhenInUseAuthorization()
  }

  func currentLocation() async -> LatLng? {
    if let latest, Date().timeIntervalSince(latest.at) < Self.freshSeconds { return latest.location }
    guard isAuthorized else { return latest?.location }
    manager.requestLocation()
    return await withCheckedContinuation { continuation in
      waiters.append(continuation)
      Task { [weak self] in
        try? await Task.sleep(nanoseconds: Self.waitMillis * 1_000_000)
        self?.flushWaiters()
      }
    }
  }

  func startTracking() {
    guard isAuthorized else { return }
    manager.allowsBackgroundLocationUpdates = true
    manager.showsBackgroundLocationIndicator = true
    manager.pausesLocationUpdatesAutomatically = false
    backgroundSession = CLBackgroundActivitySession()
    manager.startUpdatingLocation()
  }

  func stopTracking() {
    manager.stopUpdatingLocation()
    manager.allowsBackgroundLocationUpdates = false
    backgroundSession?.invalidate()
    backgroundSession = nil
  }

  private func flushWaiters() {
    let location = latest?.location
    let waiting = waiters
    waiters.removeAll()
    waiting.forEach { $0.resume(returning: location) }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let last = locations.last else { return }
    let here = LatLng(last.coordinate.latitude, last.coordinate.longitude)
    let at = last.timestamp
    MainActor.assumeIsolated {
      latest = (here, at)
      flushWaiters()
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
    MainActor.assumeIsolated { flushWaiters() }
  }

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    MainActor.assumeIsolated { authorization = status }
  }
}
