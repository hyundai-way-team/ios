import Foundation
import WayDomain

public enum PickupTexts {
  public static func of(_ text: PassengerText, timeZone: TimeZone = .seoul) -> String {
    let time = { (millis: Int64) in TimeText.hhmm(millis, timeZone: timeZone) }
    switch text {
    case .departure(let link, let driverName, let vehicle, let pickupTitle, let arrivalAtMillis):
      return departure(
        driverName: driverName,
        vehicleDescription: vehicle.description,
        plateNumber: vehicle.plateNumber,
        pickupTitle: pickupTitle,
        arrivalAt: time(arrivalAtMillis),
        link: link
      )
    case .etaChanged(let link, let beforeMillis, let afterMillis):
      return etaChanged(before: time(beforeMillis), after: time(afterMillis), link: link)
    case .arrivingSoon(let link):
      return arrivingSoon(link: link)
    }
  }

  public static func departure(driverName: String, vehicleDescription: String, plateNumber: String, pickupTitle: String, arrivalAt: String, link: String) -> String {
    "[WAY] \(driverName) 님이 데리러 가고 있어요.\n"
      + "차량: \(vehicleDescription) \(plateNumber)\n"
      + "픽업 위치: \(pickupTitle)\n"
      + "도착 예정: \(arrivalAt)\n"
      + "실시간 위치 보기 \(link)"
  }

  public static func etaChanged(before: String, after: String, link: String) -> String {
    "[WAY] 도착 시간이 \(before) → \(after)로 바뀌었어요.\n\(link)"
  }

  public static func arrivingSoon(link: String) -> String {
    "[WAY] 곧 도착해요! 약 5분 뒤 픽업 위치에 도착해요. 지금 나와서 기다려 주세요.\n\(link)"
  }
}
