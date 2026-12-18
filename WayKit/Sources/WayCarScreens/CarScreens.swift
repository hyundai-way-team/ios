import Foundation
import WayDomain

public enum CarScreens {
  public static let historyLimit = 5

  public static func home(prepared: PickupCandidate?, history: [PickupRecord], demo: PickupCandidate?, active: PickupState?) -> CarHomeContent {
    var sections: [CarListSection] = []
    if let active {
      sections.append(
        CarListSection(
          title: "진행 중",
          items: [CarListItem(id: "active", text: "\(active.plan.passenger.callName) 님 픽업", detail: active.plan.pickupPoint.description.title, target: .activePickup)]
        )
      )
    }
    if let prepared {
      sections.append(
        CarListSection(
          title: "준비한 픽업",
          items: [CarListItem(id: "prepared", text: "\(prepared.passenger.callName) 님 데리러 가기", detail: prepared.place?.name ?? "휴대폰에서 고른 위치", target: .candidate(prepared))]
        )
      )
    }
    let recent = history.sorted { $0.endedAtMillis > $1.endedAtMillis }.prefix(historyLimit)
    if !recent.isEmpty {
      sections.append(
        CarListSection(
          title: "최근 픽업",
          items: recent.map { record in
            CarListItem(id: "history-\(record.id)", text: "\(record.passenger.callName) 님", detail: record.pickupPoint.description.title, target: .candidate(PickupCandidate(record: record)))
          }
        )
      )
    }
    if let demo {
      sections.append(
        CarListSection(
          title: "데모",
          items: [CarListItem(id: "demo", text: "데모 픽업 · \(demo.passenger.callName) 님", detail: demo.place?.name, target: .candidate(demo))]
        )
      )
    }
    return CarHomeContent(title: "WAY 픽업", sections: sections, emptyTitle: "준비한 픽업이 없어요", emptySubtitle: "지난 픽업도 아직 없어요")
  }

  public static func confirmLoading(_ candidate: PickupCandidate) -> CarInfoContent {
    CarInfoContent(
      title: "\(candidate.passenger.callName) 님 픽업",
      items: [CarInfoItem("픽업 위치", candidate.place?.name ?? "휴대폰에서 고른 위치"), CarInfoItem("확인 중", "도착 시간과 정차 가능 여부를 보고 있어요")],
      buttons: []
    )
  }

  public static func confirm(_ candidate: PickupCandidate, check: PickupPointCheck, now: Int64, vehicleMissing: Bool = false) -> CarInfoContent {
    var items = [
      CarInfoItem("동승자", "\(candidate.passenger.callName) 님"),
      CarInfoItem("픽업 위치", check.point.description.title),
      CarInfoItem("도착 예정", "약 \(minutes(check.route.durationSeconds))분 · \(TimeText.hhmm(check.arrivalAtMillis)) 도착"),
    ]
    switch check.restriction {
    case .notFound:
      items.append(CarInfoItem("정차", "도착 시각에 정차할 수 있어요"))
    case .noStopping(let zone):
      items.append(CarInfoItem("정차 금지", "도착 시각에 \(zone.name) 정차 금지예요 · \(zone.rule)"))
    }
    if let destination = candidate.destination {
      items.append(CarInfoItem("목적지", destination.name))
    }
    if vehicleMissing {
      items.append(CarInfoItem("차 정보", "출발 문자에 넣을 차 정보가 없어요"))
    }
    return CarInfoContent(
      title: "\(candidate.passenger.callName) 님 픽업",
      items: items,
      buttons: check.canConfirm && !vehicleMissing ? [CarButton("출발", .start, style: .confirm)] : []
    )
  }

  public static func confirmFailed(_ candidate: PickupCandidate, message: String) -> CarInfoContent {
    CarInfoContent(
      title: "\(candidate.passenger.callName) 님 픽업",
      items: [CarInfoItem("픽업 위치", candidate.place?.name ?? "휴대폰에서 고른 위치"), CarInfoItem("확인하지 못했어요", message)],
      buttons: [CarButton("다시 확인", .retryCheck)]
    )
  }

  public static func pickup(_ s: PickupState, now: Int64) -> CarInfoContent {
    let name = s.plan.passenger.callName
    switch s.phase {
    case .driving:
      return CarInfoContent(
        title: "\(name) 님에게 가는 중",
        items: [
          CarInfoItem("픽업 위치", s.plan.pickupPoint.description.title),
          CarInfoItem("동승자", passengerLine(s)),
          CarInfoItem("남은 시간", remainingText(s)),
          CarInfoItem("도착 예정", TimeText.hhmm(s.arrivalAtMillis)),
        ],
        buttons: [CarButton("도착했어요", .arrived), CarButton("탑승 완료", .boarded, style: .confirm), CarButton("픽업 취소", .cancelPickup, style: .cancel)]
      )
    case .waiting:
      let endsAt = (s.arrivedAtMillis ?? now) + Int64(PickupPolicy.waitSeconds) * 1000
      var buttons: [CarButton] = []
      if s.callOffered { buttons.append(CarButton("전화하기", .call)) }
      buttons.append(CarButton("탑승 완료", .boarded, style: .confirm))
      buttons.append(CarButton("픽업 취소", .cancelPickup, style: .cancel))
      return CarInfoContent(
        title: "\(name) 님을 기다리는 중",
        items: [
          CarInfoItem("픽업 위치", s.plan.pickupPoint.description.title),
          CarInfoItem("대기", "\(TimeText.hhmmss(endsAt))까지 기다려요"),
          CarInfoItem("동승자", passengerLine(s)),
        ],
        buttons: buttons
      )
    case .boarded:
      var items = [CarInfoItem("탑승", s.waitedSeconds.map { "정차 후 \($0)초 만에 탑승했어요" } ?? "탑승을 확인했어요")]
      var buttons: [CarButton] = []
      if let destination = s.plan.destination {
        if s.nextCanceled {
          items.append(CarInfoItem("목적지", "\(destination.name) · 안내를 끝냈어요"))
        } else {
          items.append(CarInfoItem("목적지", "\(destination.name) · \(PickupPolicy.connectAfterBoardingSeconds)초 뒤 안내를 시작해요"))
          buttons.append(CarButton("목적지 안내", .continueToDestination, style: .confirm))
        }
        if let arrival = s.destinationArrivalAtMillis {
          items.append(CarInfoItem("목적지 도착 예정", TimeText.hhmm(arrival)))
        }
      } else if !s.nextCanceled {
        items.append(CarInfoItem("다음", "\(PickupPolicy.connectAfterBoardingSeconds)초 뒤 지도 앱을 열어요"))
      }
      buttons.append(CarButton("끝내기", .finish))
      return CarInfoContent(title: "\(name) 님 탑승 완료", items: items, buttons: buttons)
    }
  }

  public static func cancelAlert(_ s: PickupState) -> CarAlertContent {
    CarAlertContent(
      title: "\(s.plan.passenger.callName) 님 픽업을 취소할까요?",
      buttons: [CarButton("취소하기", .confirmCancel, style: .destructive), CarButton("계속하기", .keepPickup, style: .cancel)]
    )
  }

  public static func remainingText(_ s: PickupState) -> String {
    s.remainingSeconds.map { $0 <= 0 ? "곧 도착" : "약 \(minutes($0))분" } ?? "-"
  }

  public static func passengerLine(_ s: PickupState) -> String {
    let p = s.passenger
    var line: String
    switch p.sharing {
    case .declined:
      line = "링크를 열었어요 · 위치 공유 안 함"
    case .ended:
      line = "위치 공유가 끝났어요"
    case .sharing:
      if let meters = s.passengerDistanceMeters, meters <= 10 {
        line = "픽업 위치에 도착했어요"
      } else if let walk = p.walk {
        line = "걸어오는 중 · 도보 \(minutes(walk.seconds))분"
      } else if let meters = s.passengerDistanceMeters {
        line = "위치 공유 중 · 약 \(roundedMeters(meters))m"
      } else {
        line = "위치 공유 중"
      }
    case .notYet:
      line = p.linkOpened ? "링크를 열었어요" : "아직 링크를 열지 않았어요"
    }
    if p.late { line += " · 조금 늦는대요" }
    return line
  }

  public static func minutes(_ seconds: Int) -> Int { max(1, (seconds + 59) / 60) }

  static func roundedMeters(_ meters: Int) -> Int { max(10, (meters + 5) / 10 * 10) }

  public static func callURL(_ passenger: Contact) -> URL? {
    URL(string: "tel:" + String(PhoneNumbers.digits(passenger.phone)))
  }
}
