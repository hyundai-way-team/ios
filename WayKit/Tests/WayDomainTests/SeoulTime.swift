import Foundation
import WayDomain

func seoulMillis(_ text: String) -> Int64 {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = .seoul
  formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
  return Int64(formatter.date(from: text)!.timeIntervalSince1970 * 1000)
}
