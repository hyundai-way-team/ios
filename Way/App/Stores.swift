import Foundation
import Observation
import WayCarScreens
import WayData
import WayDomain

@MainActor
@Observable
final class PreparedPickupStore {
  static let key = "way.preparedPickup"
  static let savedAtKey = "way.preparedPickup.savedAt"

  private struct Saved: Equatable {
    var candidate: PickupCandidate
    var savedAtMillis: Int64?
  }

  private var saved: Saved?
  @ObservationIgnored var onChange: (@MainActor () -> Void)?
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let clock: any WayClock

  init(defaults: UserDefaults, clock: any WayClock = SystemClock()) {
    self.defaults = defaults
    self.clock = clock
    saved = Self.load(defaults, now: clock.now())
  }

  var candidate: PickupCandidate? {
    saved.map { Self.withoutExpiredTmap($0.candidate, savedAtMillis: $0.savedAtMillis, now: clock.now()) }
  }

  func save(_ candidate: PickupCandidate?) {
    if let candidate, let data = try? JSONEncoder().encode(candidate) {
      let now = clock.now()
      let savedAtMillis = Self.carriedTmapSavedAt(from: saved, to: candidate, now: now) ?? now
      saved = Saved(candidate: candidate, savedAtMillis: savedAtMillis)
      defaults.set(data, forKey: Self.key)
      defaults.set(savedAtMillis, forKey: Self.savedAtKey)
    } else {
      saved = nil
      defaults.removeObject(forKey: Self.key)
      defaults.removeObject(forKey: Self.savedAtKey)
    }
    onChange?()
  }

  static func withoutExpiredTmap(_ candidate: PickupCandidate, savedAtMillis: Int64?, now: Int64) -> PickupCandidate {
    guard TmapRetention.expired(savedAtMillis: savedAtMillis, now: now) else { return candidate }
    var kept = candidate
    if let place = kept.place, TmapRetention.isTmap(place) { kept.place = nil }
    if let destination = kept.destination, TmapRetention.isTmap(destination) { kept.destination = nil }
    return kept
  }

  private static func carriedTmapSavedAt(from old: Saved?, to candidate: PickupCandidate, now: Int64) -> Int64? {
    guard let old, let savedAtMillis = old.savedAtMillis else { return nil }
    let kept = withoutExpiredTmap(old.candidate, savedAtMillis: savedAtMillis, now: now)
    let before = [kept.place, kept.destination].compactMap { $0 }.filter(TmapRetention.isTmap)
    let carried = [candidate.place, candidate.destination].compactMap { $0 }.contains { TmapRetention.isTmap($0) && before.contains($0) }
    return carried ? savedAtMillis : nil
  }

  private static func load(_ defaults: UserDefaults, now: Int64) -> Saved? {
    guard let candidate = defaults.data(forKey: key).flatMap({ try? JSONDecoder().decode(PickupCandidate.self, from: $0) }) else { return nil }
    let savedAtMillis = (defaults.object(forKey: savedAtKey) as? NSNumber)?.int64Value
    let kept = withoutExpiredTmap(candidate, savedAtMillis: savedAtMillis, now: now)
    if kept != candidate, let data = try? JSONEncoder().encode(kept) {
      defaults.set(data, forKey: key)
    }
    return Saved(candidate: kept, savedAtMillis: savedAtMillis)
  }
}

@MainActor
@Observable
final class VehicleProfileStore {
  static let key = "way.vehicle"

  private(set) var vehicle: MyVehicle?
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
    vehicle = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(MyVehicle.self, from: $0) }
  }

  func save(_ vehicle: MyVehicle) {
    self.vehicle = vehicle
    if let data = try? JSONEncoder().encode(vehicle) { defaults.set(data, forKey: Self.key) }
  }
}

@MainActor
@Observable
final class NavigationAppStore {
  static let key = "way.navigationApp"

  private(set) var app: NavigationApp
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
    app = defaults.string(forKey: Self.key).flatMap(NavigationApp.init(rawValue:)) ?? .appleMaps
  }

  func select(_ app: NavigationApp) {
    self.app = app
    defaults.set(app.rawValue, forKey: Self.key)
  }
}
