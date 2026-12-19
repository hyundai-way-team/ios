import Foundation
import WayData
import WayDomain

@MainActor
public final class TmapPlaceRepository: PlaceRepository {
  public nonisolated static let minQueryLength = 2
  public nonisolated static let resultCount = 8
  public nonisolated static let idPrefix = "tmap:"
  public nonisolated static let nearbyAddressMeters = 30.0
  public nonisolated static let rememberedDescriptions = 20

  private let client: TmapClient
  private let location: any LocationSource
  private let fallback: any PlaceRepository
  private var tmapDescriptions: [PickupPoint] = []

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
    if case .found(let address) = await client.reverseGeocode(location), let description = Self.description(of: address) {
      remember(PickupPoint(location: location, description: description, distanceFromPlaceMeters: nil))
      return description
    }
    forget(location)
    return await fallback.describe(location)
  }

  public func describedByTmap(_ point: PickupPoint) -> Bool {
    tmapDescriptions.contains { $0.location == point.location && $0.description == point.description }
  }

  private func remember(_ point: PickupPoint) {
    forget(point.location)
    tmapDescriptions.append(point)
    if tmapDescriptions.count > Self.rememberedDescriptions {
      tmapDescriptions.removeFirst(tmapDescriptions.count - Self.rememberedDescriptions)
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
    place.id.hasPrefix(idPrefix)
  }
}
