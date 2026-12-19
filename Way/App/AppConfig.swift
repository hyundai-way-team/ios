import Foundation

struct AppConfig: Equatable {
  static let defaultServerURL = URL(string: "https://way.posktop.duckdns.org")!
  static let serverKey = "WAYServerURL"
  static let demoKey = "WAYDemoMode"
  static let tmapKey = "TMAPAppKey"
  static let tmapBaseKey = "TMAPBaseURL"

  #if DEBUG
  static let debugBuild = true
  #else
  static let debugBuild = false
  #endif

  let serverURL: URL
  let demoMode: Bool
  var tmapAppKey: String? = nil
  var tmapBaseURL: URL? = nil

  static func load(info: [String: Any]? = Bundle.main.infoDictionary, arguments: UserDefaults = .standard, debugBuild: Bool = AppConfig.debugBuild) -> AppConfig {
    let server = text(arguments.object(forKey: serverKey)) ?? text(info?[serverKey])
    let demo = flag(arguments.object(forKey: demoKey)) ?? flag(info?[demoKey]) ?? false
    let tmapBase = debugBuild ? text(info?[tmapBaseKey]).flatMap(validURL) : nil
    return AppConfig(serverURL: server.flatMap(validURL) ?? defaultServerURL, demoMode: demo, tmapAppKey: text(info?[tmapKey]), tmapBaseURL: tmapBase)
  }

  private static func text(_ value: Any?) -> String? {
    guard let value = value as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
  }

  private static func flag(_ value: Any?) -> Bool? {
    if let value = value as? Bool { return value }
    switch text(value)?.uppercased() {
    case "YES", "TRUE", "1": return true
    case "NO", "FALSE", "0": return false
    default: return nil
    }
  }

  private static func validURL(_ text: String) -> URL? {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else { return nil }
    return url
  }
}
