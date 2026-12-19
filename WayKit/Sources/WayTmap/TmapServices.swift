import Foundation
import WayDomain

public enum TmapServices {
  public static func make(
    appKey: String?,
    baseURL: URL? = nil,
    transport: any TmapTransport = URLSessionTmapTransport(),
    clock: any WayClock = SystemClock()
  ) -> TmapClient? {
    let key = appKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !key.isEmpty else { return nil }
    return TmapClient(appKey: key, baseURL: usableBaseURL(baseURL) ?? TmapClient.defaultBaseURL, transport: transport, clock: clock)
  }

  public static func usableBaseURL(_ url: URL?) -> URL? {
    guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return nil }
    return url
  }
}

public enum TmapAttribution {
  public static let places = "장소 TMAP"
  public static let routes = "경로 TMAP"
  public static let routesAndPlaces = "경로·장소 TMAP"

  public static func text(routes: Bool, places: Bool) -> String? {
    switch (routes, places) {
    case (true, true): routesAndPlaces
    case (true, false): Self.routes
    case (false, true): Self.places
    case (false, false): nil
    }
  }
}
