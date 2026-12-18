import Foundation

public enum TimeText {
  public static func hhmm(_ millis: Int64, timeZone: TimeZone = .seoul) -> String {
    let time = ZonedTime(epochMillis: millis, timeZone: timeZone)
    return pad(time.hour) + ":" + pad(time.minute)
  }

  public static func hhmmss(_ millis: Int64, timeZone: TimeZone = .seoul) -> String {
    let time = ZonedTime(epochMillis: millis, timeZone: timeZone)
    return pad(time.hour) + ":" + pad(time.minute) + ":" + pad(time.second)
  }

  private static func pad(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}
