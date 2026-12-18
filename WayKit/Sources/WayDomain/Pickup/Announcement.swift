public enum Announcement: Hashable, Sendable {
  case linkChecked(Contact)
  case passengerLate(Contact)
  case arrivingSoonSent(Contact)
  case callOffer(Contact)
  case boarded(destinationName: String?)
  case guidanceEnded

  public var text: String {
    switch self {
    case .linkChecked(let passenger):
      "\(passenger.callName) 님이 픽업 위치를 확인했어요"
    case .passengerLate(let passenger):
      "\(passenger.callName) 님이 조금 늦는대요"
    case .arrivingSoonSent(let passenger):
      "\(passenger.callName) 님에게 곧 도착한다고 알렸어요"
    case .callOffer(let passenger):
      "\(passenger.callName) 님이 아직 도착하지 않았어요. 전화를 걸까요?"
    case .boarded(let destinationName?):
      "탑승을 확인했어요. \(PickupPolicy.connectAfterBoardingSeconds)초 뒤 \(Josa.ro(destinationName)) 안내를 시작할게요."
    case .boarded(nil):
      "탑승을 확인했어요. \(PickupPolicy.connectAfterBoardingSeconds)초 뒤 기본 내비로 연결할게요."
    case .guidanceEnded:
      "탑승을 확인했어요. 안내를 종료할게요."
    }
  }
}

public struct SpokenAnnouncement: Hashable, Sendable {
  public let announcement: Announcement
  public let atMillis: Int64

  public init(_ announcement: Announcement, atMillis: Int64) {
    self.announcement = announcement
    self.atMillis = atMillis
  }
}
