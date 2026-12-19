import Foundation
import WayDomain

public enum PassengerTexts {
  public struct Alert: Hashable, Sendable {
    public let phase: PassengerView.Phase
    public let title: String
    public let body: String

    public init(phase: PassengerView.Phase, title: String, body: String) {
      self.phase = phase
      self.title = title
      self.body = body
    }
  }

  public struct Headline: Hashable, Sendable {
    public let title: String
    public let detail: String

    public init(title: String, detail: String) {
      self.title = title
      self.detail = detail
    }
  }

  public static func arrivingSoonAlert() -> Alert {
    Alert(phase: .arrivingSoon, title: "곧 도착해요", body: "약 5분 뒤 픽업 위치에 도착해요. 지금 나와서 기다려 주세요.")
  }

  public static func arrivedAlert(waitSeconds: Int) -> Alert {
    Alert(phase: .arrived, title: "차량이 픽업 위치에 도착했어요", body: "\(waitText(waitSeconds)) 안에 탑승해 주세요.")
  }

  public static func alert(for view: PassengerView) -> Alert? {
    switch view.phase {
    case .arrivingSoon: return arrivingSoonAlert()
    case .arrived: return arrivedAlert(waitSeconds: view.timer?.waitSeconds ?? 60)
    default: return nil
    }
  }

  public static func headline(_ view: PassengerView, now: Int64) -> Headline {
    let left = view.secondsLeft(serverNow: now)
    switch view.phase {
    case .enRoute:
      return Headline(
        title: "\(view.driverCallName) 님이 데리러 가고 있어요",
        detail: left < 60 ? "\(TimeText.hhmm(view.arrivalAt)) 도착 예정 · 곧 도착해요" : "\(TimeText.hhmm(view.arrivalAt)) 도착 예정 · \(minutesText(left)) 남았어요"
      )
    case .arrivingSoon:
      return Headline(title: "곧 도착해요", detail: left < 60 ? "곧 픽업 위치에 도착해요" : "\(minutesText(left)) 뒤 픽업 위치에 도착해요")
    case .arrived:
      guard let timer = view.timer else { return Headline(title: "차량이 픽업 위치에 도착했어요", detail: "픽업 위치로 와 주세요") }
      let detail = now >= timer.endsAt ? "대기 시간이 지났어요" : "\(waitText(timer.waitSeconds)) 안에 탑승해 주세요"
      return Headline(title: "차량이 픽업 위치에 도착했어요", detail: detail)
    case .boarded:
      return Headline(title: "탑승이 완료되었어요", detail: endedDetail)
    case .closed:
      return Headline(title: "픽업이 끝났어요", detail: endedDetail)
    }
  }

  public static let endedDetail = "위치 공유가 종료되었어요. 이 링크는 더 이상 사용할 수 없어요."
  public static let gone = "링크를 찾을 수 없어요. 문자의 링크를 다시 눌러 주세요."
  public static let unreachable = "서버에 닿지 않아요. 잠시 뒤 다시 열어 주세요."
  public static let noLink = "운전자가 보낸 문자의 링크를 눌러 열어 주세요."

  public static func vehicleLine(_ view: PassengerView) -> String {
    "\(view.vehicle.plateNumber) | \(view.vehicle.description)"
  }

  public static func waitText(_ seconds: Int) -> String {
    let m = seconds / 60
    let s = seconds % 60
    if m == 0 { return "\(s)초" }
    return s == 0 ? "\(m)분" : "\(m)분 \(s)초"
  }

  public static func minutesText(_ seconds: Int) -> String {
    "약 \(max(1, Int((Double(seconds) / 60).rounded())))분"
  }
}
