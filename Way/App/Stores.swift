import Foundation
import Observation
import WayCarScreens
import WayData
import WayDomain

@MainActor
@Observable
final class PreparedPickupStore {
  static let key = "way.preparedPickup"

  private(set) var candidate: PickupCandidate?
  @ObservationIgnored var onChange: (@MainActor () -> Void)?
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
    candidate = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(PickupCandidate.self, from: $0) }
  }

  func save(_ candidate: PickupCandidate?) {
    self.candidate = candidate
    if let candidate, let data = try? JSONEncoder().encode(candidate) {
      defaults.set(data, forKey: Self.key)
    } else {
      defaults.removeObject(forKey: Self.key)
    }
    onChange?()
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
