import Foundation
import WayDomain

@MainActor
public final class FilePickupHistoryRepository: PickupHistoryRepository {
  private let file: URL
  private let seed: @MainActor () -> [PickupRecord]
  private let clock: any WayClock
  private let durableDescription: @MainActor (PickupPoint) -> LocationDescription
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()

  public init(
    file: URL,
    seed: @escaping @MainActor () -> [PickupRecord] = { [] },
    clock: any WayClock = SystemClock(),
    durableDescription: @escaping @MainActor (PickupPoint) -> LocationDescription = { $0.description }
  ) {
    self.file = file
    self.seed = seed
    self.clock = clock
    self.durableDescription = durableDescription
  }

  public static func defaultFile() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("pickup_history.json")
  }

  public func recent(limit: Int) async -> [PickupRecord] { Array(load().prefix(limit)) }

  public func save(_ record: PickupRecord) async throws {
    var record = record
    record.pickupPoint.description = durableDescription(record.pickupPoint)
    try write(PickupRecords.add(load(), record))
  }

  private func load() -> [PickupRecord] {
    guard FileManager.default.fileExists(atPath: file.path) else { return seed() }
    guard let data = try? Data(contentsOf: file), let stored = try? decoder.decode([StoredPickup].self, from: data) else { return [] }
    let records = stored.map(\.domain)
    let now = clock.now()
    let kept = records.map { TmapRetention.withoutExpiredTmap($0, now: now) }
    if kept != records { try? write(kept) }
    return kept
  }

  private func write(_ records: [PickupRecord]) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try encoder.encode(records.map(StoredPickup.init)).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}

private struct StoredLatLng: Codable {
  let lat: Double
  let lng: Double
}

private struct StoredPlace: Codable {
  let id: String
  let name: String
  let address: String
  let location: StoredLatLng
}

private struct StoredPickup: Codable {
  let id: String
  let passengerId: String
  let passengerName: String
  let passengerPhone: String
  let place: StoredPlace?
  let pickupPoint: StoredLatLng
  let pickupTitle: String
  let pickupDetail: String
  let distanceFromPlaceMeters: Int?
  let boarded: Bool
  let pickupLocationChanges: Int
  let waitedSeconds: Int?
  let endedAtEpochMillis: Int64

  init(_ r: PickupRecord) {
    id = r.id
    passengerId = r.passenger.id
    passengerName = r.passenger.name
    passengerPhone = r.passenger.phone
    place = r.place.map { StoredPlace(id: $0.id, name: $0.name, address: $0.address, location: StoredLatLng(lat: $0.location.latitude, lng: $0.location.longitude)) }
    pickupPoint = StoredLatLng(lat: r.pickupPoint.location.latitude, lng: r.pickupPoint.location.longitude)
    pickupTitle = r.pickupPoint.description.title
    pickupDetail = r.pickupPoint.description.detail
    distanceFromPlaceMeters = r.pickupPoint.distanceFromPlaceMeters
    boarded = r.boarded
    pickupLocationChanges = r.pickupLocationChanges
    waitedSeconds = r.waitedSeconds
    endedAtEpochMillis = r.endedAtMillis
  }

  var domain: PickupRecord {
    PickupRecord(
      id: id,
      passenger: Contact(id: passengerId, name: passengerName, phone: passengerPhone),
      place: place.map { Place(id: $0.id, name: $0.name, address: $0.address, location: LatLng($0.location.lat, $0.location.lng)) },
      pickupPoint: PickupPoint(
        location: LatLng(pickupPoint.lat, pickupPoint.lng),
        description: LocationDescription(title: pickupTitle, detail: pickupDetail),
        distanceFromPlaceMeters: distanceFromPlaceMeters
      ),
      boarded: boarded,
      pickupLocationChanges: pickupLocationChanges,
      waitedSeconds: waitedSeconds,
      endedAtMillis: endedAtEpochMillis
    )
  }
}
