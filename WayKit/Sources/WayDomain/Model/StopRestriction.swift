import Foundation

public enum DayOfWeek: Int, CaseIterable, Comparable, Hashable, Sendable {
  case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

  public init?(serverName: String) {
    guard let day = DayOfWeek.allCases.first(where: { $0.serverName == serverName }) else { return nil }
    self = day
  }

  public var serverName: String {
    switch self {
    case .monday: "MONDAY"
    case .tuesday: "TUESDAY"
    case .wednesday: "WEDNESDAY"
    case .thursday: "THURSDAY"
    case .friday: "FRIDAY"
    case .saturday: "SATURDAY"
    case .sunday: "SUNDAY"
    }
  }

  public static func < (lhs: DayOfWeek, rhs: DayOfWeek) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct ZonedTime: Hashable, Sendable {
  public let dayOfWeek: DayOfWeek
  public let hour: Int
  public let minute: Int
  public let second: Int

  public init(epochMillis: Int64, timeZone: TimeZone) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let date = Date(timeIntervalSince1970: Double(epochMillis) / 1000)
    let parts = calendar.dateComponents([.weekday, .hour, .minute, .second], from: date)
    dayOfWeek = DayOfWeek(rawValue: (parts.weekday! + 5) % 7 + 1)!
    hour = parts.hour!
    minute = parts.minute!
    second = parts.second!
  }
}

public struct ZoneSchedule: Hashable, Sendable {
  public let days: Set<DayOfWeek>
  public let startMinute: Int
  public let endMinute: Int

  public init(days: Set<DayOfWeek>, startMinute: Int, endMinute: Int) {
    self.days = days
    self.startMinute = startMinute
    self.endMinute = endMinute
  }

  public func isActive(at time: ZonedTime) -> Bool {
    let minute = time.hour * 60 + time.minute
    return days.contains(time.dayOfWeek) && minute >= startMinute && minute < endMinute
  }
}

public struct RestrictedZone: Hashable, Sendable {
  public let id: String
  public let name: String
  public let rule: String
  public let path: [LatLng]
  public let radiusMeters: Double
  public let schedule: ZoneSchedule?

  public init(id: String, name: String, rule: String, path: [LatLng], radiusMeters: Double = 10.0, schedule: ZoneSchedule? = nil) {
    self.id = id
    self.name = name
    self.rule = rule
    self.path = path
    self.radiusMeters = radiusMeters
    self.schedule = schedule
  }
}

public enum StopRestriction: Hashable, Sendable {
  case notFound
  case noStopping(RestrictedZone)
}
