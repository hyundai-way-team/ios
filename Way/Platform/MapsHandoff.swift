import CarPlay
import UIKit
import WayData
import WayDomain

@MainActor
final class MapsHandoff: NavigationHandoff {
  weak var carScene: CPTemplateApplicationScene?

  private let openOnCar: @MainActor (CPTemplateApplicationScene, URL) -> Void
  private let openOnPhone: @MainActor (URL) -> Void

  init(
    openOnCar: @escaping @MainActor (CPTemplateApplicationScene, URL) -> Void = { scene, url in scene.open(url, options: nil, completionHandler: nil) },
    openOnPhone: @escaping @MainActor (URL) -> Void = { url in UIApplication.shared.open(url) }
  ) {
    self.openOnCar = openOnCar
    self.openOnPhone = openOnPhone
  }

  func navigate(to destination: LatLng, name: String) throws {
    open(MapsLinks.directions(to: destination))
  }

  func openDefaultNavigation() throws {
    open(MapsLinks.maps)
  }

  func open(_ url: URL) {
    if let carScene {
      openOnCar(carScene, url)
    } else {
      openOnPhone(url)
    }
  }
}
