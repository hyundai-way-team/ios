import Foundation

public struct PassengerLink: Hashable, Sendable, Identifiable {
  public static let tokenLength = 22

  public let server: URL
  public let token: String

  public var id: String { token }

  public static func parse(_ url: URL) -> PassengerLink? { PassengerLink(url: url) }

  private init?(url: URL) {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
      let host = components.host, !host.isEmpty,
      components.user == nil, components.password == nil
    else { return nil }
    let parts = components.path.split(separator: "/", omittingEmptySubsequences: true)
    guard parts.count == 2, parts[0] == "p", Self.isToken(String(parts[1])) else { return nil }
    var base = URLComponents()
    base.scheme = scheme
    base.host = host
    base.port = components.port
    guard let server = base.url else { return nil }
    self.server = server
    token = String(parts[1])
  }

  public var pageURL: URL {
    server.appendingPathComponent("p").appendingPathComponent(token)
  }

  static func isToken(_ text: String) -> Bool {
    text.count == tokenLength && text.unicodeScalars.allSatisfy { scalar in
      switch scalar {
      case "A"..."Z", "a"..."z", "0"..."9", "-", "_": return true
      default: return false
      }
    }
  }
}

@MainActor
public final class PassengerLinkStore {
  public static let retentionMillis: Int64 = 12 * 60 * 60 * 1000
  static let urlKey = "way.passenger.lastLink"
  static let savedAtKey = "way.passenger.lastLinkSavedAt"

  private let defaults: UserDefaults
  private let now: () -> Int64

  public init(defaults: UserDefaults = .standard, now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
    self.defaults = defaults
    self.now = now
  }

  public func save(_ link: PassengerLink) {
    defaults.set(link.pageURL.absoluteString, forKey: Self.urlKey)
    defaults.set(Double(now()), forKey: Self.savedAtKey)
  }

  public func load() -> PassengerLink? {
    guard let text = defaults.string(forKey: Self.urlKey), let url = URL(string: text), let link = PassengerLink.parse(url) else { return nil }
    let savedAt = Int64(defaults.double(forKey: Self.savedAtKey))
    guard now() - savedAt < Self.retentionMillis else {
      clear()
      return nil
    }
    return link
  }

  public func clear() {
    defaults.removeObject(forKey: Self.urlKey)
    defaults.removeObject(forKey: Self.savedAtKey)
  }
}
