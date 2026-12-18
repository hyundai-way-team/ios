import Foundation
import WayDomain

public struct FakePassengerScenario: Hashable, Sendable {
  public var opensLinkAfterMillis: Int64 = 4_000
  public var sharesLocation = true
  public var homeDistanceMeters = 130.0
  public var walkSpeedMetersPerSecond = 1.3
  public var updateIntervalMillis: Int64 = 1_000

  public init() {}
}

public struct FakeSms: Hashable, Sendable {
  public let pickupId: String
  public let to: String
  public let text: String
  public let atMillis: Int64
}

@MainActor
public final class DemoWayApi: WayAPI, PassengerUpdates {
  @MainActor
  private final class Session {
    let id: String
    let request: CreatePickupRequest
    let url: String
    let status = ValueChannel(PassengerStatusResponse())
    var waitingToLeave = false
    var leaveRequested = false
    var simulation: Task<Void, Never>?

    init(id: String, request: CreatePickupRequest, url: String) {
      self.id = id
      self.request = request
      self.url = url
    }
  }

  private let clock: any WayClock
  private let scenario: FakePassengerScenario
  private let log: @MainActor (String) -> Void
  private var sessions: [String: Session] = [:]
  private var counter = 0
  public private(set) var messages: [FakeSms] = []

  public init(clock: any WayClock = SystemClock(), scenario: FakePassengerScenario = FakePassengerScenario(), log: @escaping @MainActor (String) -> Void = { _ in }) {
    self.clock = clock
    self.scenario = scenario
    self.log = log
  }

  public func searchPlaces(query: String) async -> ApiState<[PlaceResponse]> {
    let q = Self.normalized(query)
    if q.isEmpty { return .success([]) }
    let found = FakeWorld.places
      .filter { Self.normalized($0.name).contains(q) || Self.normalized($0.address).contains(q) }
      .enumerated()
      .sorted { (Self.normalized($0.element.name).hasPrefix(q) ? 0 : 1, $0.offset) < (Self.normalized($1.element.name).hasPrefix(q) ? 0 : 1, $1.offset) }
      .prefix(5)
      .map { PlaceResponse(id: $0.element.id, name: $0.element.name, address: $0.element.address, location: $0.element.location.dto) }
    return .success(Array(found))
  }

  public func describeLocation(lat: Double, lng: Double) async -> ApiState<LocationDescriptionResponse> {
    let p = LatLng(lat, lng)
    let landmark = FakeWorld.landmarks.min { Geo.distanceMeters(p, $0.location) < Geo.distanceMeters(p, $1.location) }
    let toRoad = min(Geo.distanceToPathMeters(p, FakeWorld.sinchonRoNorth), Geo.distanceToPathMeters(p, FakeWorld.sinchonRoSouth))
    let nearRoad = toRoad <= 40
    let north = FakeWorld.latitudeAt(FakeWorld.sinchonRoNorth, longitude: p.longitude)
    let south = FakeWorld.latitudeAt(FakeWorld.sinchonRoSouth, longitude: p.longitude)
    var side: String?
    if let north, p.latitude > north {
      side = "북쪽"
    } else if let south, p.latitude < south {
      side = "남쪽"
    }
    let title: String
    if let landmark, Geo.distanceMeters(p, landmark.location) <= 18 {
      title = landmark.title
    } else if nearRoad, let side {
      title = "신촌로 도로 \(side) 길가"
    } else if nearRoad {
      title = "신촌로 도로 위"
    } else {
      title = "지도에서 고른 위치"
    }
    let detail: String
    if nearRoad, side == nil {
      detail = "차로 한가운데예요 · 길가로 옮겨 주세요"
    } else if nearRoad, side == "북쪽", Geo.distanceMeters(p, FakeWorld.villaAlleyEntrance) <= 30 {
      detail = "신촌로 · 도로 북쪽(빌라 쪽) 인도"
    } else if nearRoad, let side {
      detail = "신촌로 · 도로 \(side) 인도"
    } else {
      detail = "큰길에서 떨어진 곳 · 골목 안일 수 있어요"
    }
    return .success(LocationDescriptionResponse(title: title, detail: detail))
  }

  public func stopZones(lat: Double, lng: Double, radiusMeters: Int) async -> ApiState<[StopZoneResponse]> {
    let c = LatLng(lat, lng)
    let zones = FakeWorld.zones.filter { Geo.distanceToPathMeters(c, $0.path) <= Double(radiusMeters) }.map { zone in
      StopZoneResponse(
        id: zone.id,
        name: zone.name,
        rule: zone.rule,
        path: zone.path.map(\.dto),
        radiusMeters: zone.radiusMeters,
        days: zone.days?.sorted().map(\.serverName),
        startMinute: zone.startMinute,
        endMinute: zone.endMinute
      )
    }
    return .success(zones)
  }

  public func createPickup(_ request: CreatePickupRequest) async -> ApiState<CreatePickupResponse> {
    counter += 1
    let id = "pickup-\(counter)"
    let url = "https://way.mock/p/\(String(UInt32(bitPattern: Self.javaHashCode(id)), radix: 36))"
    let session = Session(id: id, request: request, url: url)
    sessions[id] = session
    sms(
      session,
      PickupTexts.departure(
        driverName: request.driverName,
        vehicleDescription: request.vehicleDescription,
        plateNumber: request.plateNumber,
        pickupTitle: request.pickupTitle,
        arrivalAt: TimeText.hhmm(request.arrivalAtEpochMillis),
        link: url
      )
    )
    session.simulation = Task { [weak self, weak session] in
      guard let self, let session else { return }
      await self.simulatePassenger(session)
    }
    return .success(CreatePickupResponse(pickupId: id, shareUrl: url))
  }

  public func passengerUpdates(pickupId: String) -> Feed<PassengerStatusResponse> {
    guard let session = sessions[pickupId] else { return Feed { _, _ in Subscription.empty() } }
    return session.status.feed
  }

  public func status(of pickupId: String) -> PassengerStatusResponse? { sessions[pickupId]?.status.value }

  public func reportDriver(pickupId: String, _ request: DriverStatusRequest) async -> ApiState<Void> {
    log("차량 위치 보고 \(pickupId) 남은 \(request.remainingSeconds)s \(request.remainingMeters)m")
    return .success(())
  }

  public func sendNotification(pickupId: String, _ request: NotificationRequest) async -> ApiState<Void> {
    guard let session = sessions[pickupId] else { return .success(()) }
    let eta = TimeText.hhmm(request.arrivalAtEpochMillis)
    switch request.type {
    case NotificationType.etaChanged:
      let before = request.previousArrivalAtEpochMillis.map { TimeText.hhmm($0) } ?? "?"
      sms(session, PickupTexts.etaChanged(before: before, after: eta, link: session.url))
    case NotificationType.arrivingSoon:
      sms(session, PickupTexts.arrivingSoon(link: session.url))
      leave(session)
    default:
      break
    }
    return .success(())
  }

  public func reportArrival(pickupId: String, _ request: ArrivalRequest) async -> ApiState<Void> {
    guard let session = sessions[pickupId] else { return .success(()) }
    leave(session)
    log("정차 \(pickupId) — 동승자 웹에 \(request.waitSeconds)초 대기 타이머")
    return .success(())
  }

  public func completePickup(pickupId: String, _ request: CompletePickupRequest) async -> ApiState<Void> {
    guard let session = sessions.removeValue(forKey: pickupId) else { return .success(()) }
    session.simulation?.cancel()
    var ended = session.status.value
    ended.sharing = SharingWire.ended
    ended.location = nil
    session.status.value = ended
    log("픽업 끝 \(pickupId) — 위치 공유 끝, 링크 만료 (탑승 \(request.boarded) · 대기 \(request.waitedSeconds.map(String.init) ?? "-")초)")
    return .success(())
  }

  private func leave(_ session: Session) {
    session.leaveRequested = true
    if session.waitingToLeave {
      session.waitingToLeave = false
      session.simulation = Task { [weak self, weak session] in
        guard let self, let session else { return }
        await self.walk(session)
      }
    }
  }

  private func simulatePassenger(_ session: Session) async {
    do {
      try await clock.sleep(milliseconds: scenario.opensLinkAfterMillis)
    } catch {
      return
    }
    let pickup = session.request.pickupPoint.domain
    guard scenario.sharesLocation else {
      session.status.value = PassengerStatusResponse(linkOpened: true, sharing: SharingWire.declined)
      return
    }
    let home = Geo.offset(pickup, east: 0, north: scenario.homeDistanceMeters)
    session.status.value = PassengerStatusResponse(linkOpened: true, sharing: SharingWire.sharing, location: home.dto)
    if session.leaveRequested {
      await walk(session)
    } else {
      session.waitingToLeave = true
    }
  }

  private func walk(_ session: Session) async {
    let pickup = session.request.pickupPoint.domain
    guard let home = session.status.value.location?.domain else { return }
    let path = [home, pickup]
    let total = Geo.pathLengthMeters(path)
    var walked = 0.0
    while walked < total {
      do {
        try await clock.sleep(milliseconds: scenario.updateIntervalMillis)
      } catch {
        return
      }
      walked = min(total, walked + scenario.walkSpeedMetersPerSecond * Double(scenario.updateIntervalMillis) / 1000)
      var moved = session.status.value
      moved.location = Geo.pointAlong(path, meters: walked).dto
      session.status.value = moved
    }
  }

  private func sms(_ session: Session, _ text: String) {
    messages.append(FakeSms(pickupId: session.id, to: session.request.passengerName, text: text, atMillis: clock.now()))
    log("문자 사본(차가 보냄) → \(session.request.passengerName): \(text)")
  }

  private static func normalized(_ text: String) -> String {
    String(text.unicodeScalars.filter { !$0.properties.isWhitespace }.map(Character.init)).lowercased()
  }

  static func javaHashCode(_ text: String) -> Int32 {
    text.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
  }
}

@MainActor
public final class ApiPlaceRepository: PlaceRepository {
  private let api: any WayAPI

  public init(api: any WayAPI) {
    self.api = api
  }

  public func search(_ query: String) async -> [Place] {
    (await api.searchPlaces(query: query)).value?.map(\.domain) ?? []
  }

  public func describe(_ location: LatLng) async -> LocationDescription {
    (await api.describeLocation(lat: location.latitude, lng: location.longitude)).value?.domain
      ?? LocationDescription(title: "지도에서 고른 위치", detail: "")
  }
}
