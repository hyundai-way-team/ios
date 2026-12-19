import Foundation
import WayData
import WayDomain

@MainActor
public final class TmapPlaceRepository: PlaceRepository {
  public nonisolated static let minQueryLength = 2
  public nonisolated static let resultCount = 8
  public nonisolated static let idPrefix = TmapRetention.placeIdPrefix
  public nonisolated static let nearbyAddressMeters = 30.0
  public nonisolated static let rememberedDescriptions = 20
  public nonisolated static let unnamedDescription = LocationDescription(title: "지도에서 고른 위치", detail: "")

  private let client: TmapClient
  private let location: any LocationSource
  private let fallback: any PlaceRepository
  private var tmapDescriptions: [PickupPoint] = []
  private var plainDescriptions: [(point: PickupPoint, plain: PlainWording)] = []

  public init(client: TmapClient, location: any LocationSource, fallback: any PlaceRepository) {
    self.client = client
    self.location = location
    self.fallback = fallback
  }

  public func search(_ query: String) async -> [Place] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= Self.minQueryLength else { return [] }
    let center = await location.currentLocation()
    if case .found(let pois) = await client.searchPois(trimmed, center: center, count: Self.resultCount) {
      let places = pois.prefix(Self.resultCount).compactMap(Self.place)
      if !places.isEmpty { return places }
    }
    guard !Task.isCancelled else { return [] }
    return await fallback.search(query)
  }

  public func describe(_ location: LatLng) async -> LocationDescription {
    let fallback = self.fallback
    let wording = PlainWording()
    let plain = Task {
      let description = await fallback.describe(location)
      wording.value = description
      return description
    }
    if case .found(let address) = await client.reverseGeocode(location), let description = Self.description(of: address) {
      let point = PickupPoint(location: location, description: description, distanceFromPlaceMeters: nil)
      remember(point)
      rememberPlain(wording, for: point)
      return description
    }
    forget(location)
    return await plain.value
  }

  public func describedByTmap(_ point: PickupPoint) -> Bool {
    tmapDescriptions.contains { Self.sameWording($0, point) }
  }

  public func durableDescription(of point: PickupPoint) -> LocationDescription {
    let plain = plainDescriptions.last { Self.sameWording($0.point, point) }
    if let value = plain?.plain.value { return value }
    return plain != nil || describedByTmap(point) ? Self.unnamedDescription : point.description
  }

  private nonisolated static func sameWording(_ a: PickupPoint, _ b: PickupPoint) -> Bool {
    a.location == b.location && a.description == b.description
  }

  private func remember(_ point: PickupPoint) {
    forget(point.location)
    tmapDescriptions.append(point)
    if tmapDescriptions.count > Self.rememberedDescriptions {
      tmapDescriptions.removeFirst(tmapDescriptions.count - Self.rememberedDescriptions)
    }
  }

  private func rememberPlain(_ plain: PlainWording, for point: PickupPoint) {
    plainDescriptions.removeAll { Self.sameWording($0.point, point) }
    plainDescriptions.append((point, plain))
    if plainDescriptions.count > Self.rememberedDescriptions {
      plainDescriptions.removeFirst(plainDescriptions.count - Self.rememberedDescriptions)
    }
  }

  private func forget(_ location: LatLng) {
    tmapDescriptions.removeAll { $0.location == location }
  }

  public nonisolated static func place(_ poi: TmapPoi) -> Place? {
    guard let location = poi.location else { return nil }
    return Place(id: idPrefix + poi.id, name: poi.name, address: poi.roadAddress ?? poi.address, location: location)
  }

  public nonisolated static func description(of address: TmapAddress) -> LocationDescription? {
    guard (address.mappingDistance ?? 0) <= nearbyAddressMeters else {
      guard let lot = address.lot, let lotAddress = address.lotAddress else { return nil }
      return LocationDescription(title: "\(lot) 앞", detail: lotAddress)
    }
    let building = address.buildingName.trimmingCharacters(in: .whitespaces)
    guard let spot = [building, address.road ?? "", address.lot ?? ""].first(where: { !$0.isEmpty }) else { return nil }
    let lastOfFull = address.full.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    return LocationDescription(title: "\(spot) 앞", detail: address.roadAddress ?? address.lotAddress ?? lastOfFull)
  }

  public nonisolated static func isTmap(_ place: Place) -> Bool {
    TmapRetention.isTmap(place)
  }
}

@MainActor
private final class PlainWording {
  var value: LocationDescription?
}
