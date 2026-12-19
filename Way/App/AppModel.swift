import CarPlay
import Foundation
import Observation
import OSLog
import WayCarScreens
import WayData
import WayDomain
import WayTmap
import WayTmapMap

@MainActor
@Observable
final class AppModel {
  static let shared = AppModel(config: .load())

  static let demoDestination = Place(id: "demo-yeonnam", name: "연남동 00 식당", address: "서울 마포구 연남동", location: LatLng(37.5620, 126.9250))

  let config: AppConfig
  let location: CoreLocationSource
  let handoff: MapsHandoff
  let messenger = PhoneMessenger()
  let composer: MessageComposer
  let prepared: PreparedPickupStore
  let vehicleStore: VehicleProfileStore
  let navigationApps: NavigationAppStore
  let places: any PlaceRepository
  let routeEstimator: (any RouteEstimator)?
  let tmapMap: TmapMapSession
  let coordinator: PickupCoordinator
  let checkPoint: CheckPickupPointUseCase
  let carSession: CarSession
  let errors = ErrorLog()

  private(set) var pickup: PickupState?
  private(set) var departureText: OutgoingText?

  @ObservationIgnored private let clock: any WayClock
  @ObservationIgnored private let speaker = AnnouncementSpeaker()
  @ObservationIgnored private var relay: AnnouncementRelay?
  @ObservationIgnored private var subscriptions: [Subscription] = []

  init(config: AppConfig, defaults: UserDefaults = .standard, historyFile: URL = FilePickupHistoryRepository.defaultFile(), clock: any WayClock = SystemClock()) {
    self.config = config
    self.clock = clock
    location = CoreLocationSource()
    let navigationApps = NavigationAppStore(defaults: defaults)
    self.navigationApps = navigationApps
    handoff = MapsHandoff(app: { navigationApps.app }, tmapAppKey: config.tmapAppKey)
    prepared = PreparedPickupStore(defaults: defaults, clock: clock)
    vehicleStore = VehicleProfileStore(defaults: defaults)
    composer = MessageComposer(messenger: messenger)
    messenger.attach(composer)
    tmapMap = TmapMapSession(appKey: config.demoMode ? nil : config.tmapAppKey)

    let api: any WayAPI
    let updates: any PassengerUpdates
    let navigator: any Navigator
    if config.demoMode {
      let demo = DemoWayApi(clock: clock)
      api = demo
      updates = demo
      navigator = SimulatedNavigator(clock: clock)
      places = ApiPlaceRepository(api: demo)
      routeEstimator = nil
    } else {
      let client = WayApiClient(serverURL: config.serverURL)
      let tmap = TmapServices.make(appKey: config.tmapAppKey, baseURL: config.tmapBaseURL, clock: clock)
      api = client
      updates = PassengerSocket(serverURL: config.serverURL, transport: URLSessionWebSocketTransport(), clock: clock)
      let estimator = Self.realRoutes(tmap: tmap, server: client, clock: clock)
      routeEstimator = estimator
      navigator = PhoneNavigator(location: location, handoff: handoff, estimator: estimator, clock: clock)
      places = Self.realPlaces(tmap: tmap, location: location)
    }
    let demoMode = config.demoMode
    let tmapPlaces = places as? TmapPlaceRepository
    let history = FilePickupHistoryRepository(
      file: historyFile,
      seed: { demoMode ? FakeWorld.demoHistory(now: clock.now()) : [] },
      clock: clock,
      durableDescription: { point in tmapPlaces?.durableDescription(of: point) ?? point.description }
    )
    let errors = self.errors
    coordinator = PickupCoordinator(
      pickups: WayPickupRepository(api: api, updates: updates),
      history: history,
      navigator: navigator,
      boardingSensor: ManualBoardingSensor(),
      messenger: messenger,
      clock: clock,
      onError: { what, error in errors.report(what, error) }
    )
    checkPoint = CheckPickupPointUseCase(places: places, restrictions: WayStopRestrictionRepository(api: api), navigator: navigator, clock: clock)
    let vehicleStore = self.vehicleStore
    let preparedStore = prepared
    let carHandoff = handoff
    var directions: (@MainActor (LatLng, String) -> URL)?
    if !demoMode {
      directions = { @MainActor location, name in carHandoff.carDirections(to: location, name: name) }
    }
    carSession = CarSession(
      coordinator: coordinator,
      history: history,
      checkPoint: checkPoint,
      vehicles: FixedVehicleProfile(load: { vehicleStore.vehicle }),
      prepared: { preparedStore.candidate },
      demo: demoMode ? Self.demoCandidate : nil,
      vehicleReady: { demoMode || vehicleStore.vehicle != nil },
      directions: directions,
      clock: clock
    )
  }

  var needsVehicle: Bool { !config.demoMode && vehicleStore.vehicle == nil }

  var asksTmapForPlaces: Bool { places is TmapPlaceRepository }

  var usesTmapRoutes: Bool { routeEstimator is TmapRouteEstimator }

  func tmapAttribution(place: Place?, point: PickupPoint?, routeLine: [LatLng]?) -> String? {
    let placeFromTmap = place.map(TmapPlaceRepository.isTmap) ?? false
    let pointFromTmap = point.map { (places as? TmapPlaceRepository)?.describedByTmap($0) ?? false } ?? false
    return TmapAttribution.text(routes: usesTmapRoutes && routeLine != nil, places: placeFromTmap || pointFromTmap)
  }

  static func realPlaces(tmap: TmapClient?, location: CoreLocationSource) -> any PlaceRepository {
    let apple = MapKitPlaceRepository(location: location)
    guard let tmap else { return apple }
    return TmapPlaceRepository(client: tmap, location: location, fallback: apple)
  }

  static func realRoutes(tmap: TmapClient?, server: any CarRouteAPI, clock: any WayClock) -> any RouteEstimator {
    TmapRouteEstimator.wrap(ServerRouteEstimator(api: server, clock: clock), client: tmap, clock: clock)
  }

  static var demoCandidate: PickupCandidate {
    PickupCandidate(passenger: FakeWorld.contacts[0], place: FakeWorld.places[0], pickupPoint: FakeWorld.villaAlleyEntrance, destination: demoDestination)
  }

  func start() {
    guard relay == nil else { return }
    relay = AnnouncementRelay(coordinator: coordinator) { [speaker] text in speaker.speak(text) }
    subscriptions.append(coordinator.stateChanges.subscribe { [weak self] state in
      self?.pickup = state
      if state == nil { self?.departureText = nil }
    })
    subscriptions.append(messenger.pendingDeparture.feed.observe { [weak self] text in
      if let text { self?.departureText = text }
    })
    prepared.onChange = { [weak self] in
      guard let self else { return }
      Task { await self.carSession.reloadHome() }
    }
  }

  var carScene: CPTemplateApplicationScene? {
    get { handoff.carScene }
    set { handoff.carScene = newValue }
  }

  func sendDepartureText() {
    guard let text = departureText else { return }
    composer.presentComposer(text)
  }

  func cancelPickup() {
    coordinator.cancel()
  }

  func finishPickup() {
    coordinator.finish()
  }
}

@MainActor
@Observable
final class ErrorLog {
  private(set) var message: String?
  @ObservationIgnored private let log = Logger(subsystem: "com.kscho.way.ios", category: "pickup")

  func report(_ what: String, _ error: any Error) {
    log.error("\(what, privacy: .public) 실패: \(error.localizedDescription, privacy: .public)")
    message = "\(what): \(error.localizedDescription)"
  }

  func clear() {
    message = nil
  }
}
