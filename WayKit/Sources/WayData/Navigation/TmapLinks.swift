import Foundation
import WayDomain

public enum TmapLinks {
  public static let schemes = ["tmap", "tmapku"]

  public static let appStore = URL(string: "https://apps.apple.com/kr/app/id431589174")!

  public static func appRoute(appKey: String, name: String, destination: LatLng) -> URL {
    URL(
      string: "https://apis.openapi.sk.com/tmap/app/routes?appKey=\(encode(appKey))&goalname=\(encode(name))"
        + "&goalx=\(coordinate(destination.longitude))&goaly=\(coordinate(destination.latitude))"
    )!
  }

  public static func unofficialScheme(name: String, destination: LatLng, scheme: String = "tmap") -> URL {
    URL(string: "\(scheme)://?rGoName=\(encode(name))&rGoX=\(coordinate(destination.longitude))&rGoY=\(coordinate(destination.latitude))")!
  }

  public static func phoneRoute(appKey: String?, name: String, destination: LatLng, scheme: String = "tmap") -> URL {
    let key = appKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return key.isEmpty ? unofficialScheme(name: name, destination: destination, scheme: scheme) : appRoute(appKey: key, name: name, destination: destination)
  }

  public static func coordinate(_ value: Double) -> String {
    String(format: "%.6f", value)
  }

  public static func encode(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
  }

  private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

public enum NavigationApp: String, CaseIterable, Codable, Sendable {
  case appleMaps
  case tmap

  public var title: String {
    switch self {
    case .appleMaps: "지도"
    case .tmap: "TMAP"
    }
  }
}

public enum DirectionsLinks {
  public static func car(to destination: LatLng, name: String, app: NavigationApp, tmapScheme: String?) -> URL {
    guard app == .tmap, let tmapScheme else { return MapsLinks.directions(to: destination) }
    return TmapLinks.unofficialScheme(name: name, destination: destination, scheme: tmapScheme)
  }

  public static func phone(to destination: LatLng, name: String, app: NavigationApp, tmapScheme: String?, appKey: String?) -> URL {
    guard app == .tmap, let tmapScheme else { return MapsLinks.directions(to: destination) }
    return TmapLinks.phoneRoute(appKey: appKey, name: name, destination: destination, scheme: tmapScheme)
  }

  public static func installedTmapScheme(canOpen: (URL) -> Bool) -> String? {
    TmapLinks.schemes.first { canOpen(URL(string: "\($0)://")!) }
  }
}
