import CarPlay
import UIKit
import WayData
import WayDomain

@MainActor
final class MapsHandoff: NavigationHandoff {
  weak var carScene: CPTemplateApplicationScene?

  private let app: @MainActor () -> NavigationApp
  private let tmapAppKey: String?
  private let canOpen: @MainActor (URL) -> Bool
  private let openOnCar: @MainActor (CPTemplateApplicationScene, URL) -> Void
  private let openOnPhone: @MainActor (URL) -> Void

  init(
    app: @escaping @MainActor () -> NavigationApp = { .appleMaps },
    tmapAppKey: String? = nil,
    canOpen: @escaping @MainActor (URL) -> Bool = { url in UIApplication.shared.canOpenURL(url) },
    openOnCar: @escaping @MainActor (CPTemplateApplicationScene, URL) -> Void = { scene, url in scene.open(url, options: nil, completionHandler: nil) },
    openOnPhone: @escaping @MainActor (URL) -> Void = { url in UIApplication.shared.open(url) }
  ) {
    self.app = app
    self.tmapAppKey = tmapAppKey
    self.canOpen = canOpen
    self.openOnCar = openOnCar
    self.openOnPhone = openOnPhone
  }

  var tmapScheme: String? {
    let canOpen = self.canOpen
    return DirectionsLinks.installedTmapScheme { canOpen($0) }
  }

  var tmapInstalled: Bool { tmapScheme != nil }

  func carDirections(to destination: LatLng, name: String) -> URL {
    DirectionsLinks.car(to: destination, name: name, app: app(), tmapScheme: tmapScheme)
  }

  func navigate(to destination: LatLng, name: String) throws {
    if let carScene {
      openOnCar(carScene, carDirections(to: destination, name: name))
    } else {
      openOnPhone(DirectionsLinks.phone(to: destination, name: name, app: app(), tmapScheme: tmapScheme, appKey: tmapAppKey))
    }
  }

  func openDefaultNavigation() throws {
    if app() == .tmap, let tmapScheme {
      open(URL(string: "\(tmapScheme)://")!)
    } else {
      open(MapsLinks.maps)
    }
  }

  func open(_ url: URL) {
    if let carScene {
      openOnCar(carScene, url)
    } else {
      openOnPhone(url)
    }
  }
}
