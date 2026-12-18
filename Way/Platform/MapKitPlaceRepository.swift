import CoreLocation
import MapKit
import WayDomain

@MainActor
final class MapKitPlaceRepository: PlaceRepository {
  static let searchRadiusMeters: CLLocationDistance = 20_000
  static let maxResults = 8

  private let location: CoreLocationSource
  private let geocoder = CLGeocoder()

  init(location: CoreLocationSource) {
    self.location = location
  }

  func search(_ query: String) async -> [Place] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = trimmed
    request.resultTypes = [.pointOfInterest, .address]
    if let here = await location.currentLocation() {
      request.region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: here.latitude, longitude: here.longitude),
        latitudinalMeters: Self.searchRadiusMeters,
        longitudinalMeters: Self.searchRadiusMeters
      )
    }
    guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
    return response.mapItems.prefix(Self.maxResults).map { item in
      let coordinate = item.placemark.coordinate
      let point = LatLng(coordinate.latitude, coordinate.longitude)
      return Place(
        id: "mk:\(coordinate.latitude),\(coordinate.longitude)",
        name: item.name ?? "이름 없는 장소",
        address: item.placemark.title ?? "",
        location: point
      )
    }
  }

  func describe(_ location: LatLng) async -> LocationDescription {
    let placemark = try? await geocoder.reverseGeocodeLocation(CLLocation(latitude: location.latitude, longitude: location.longitude)).first
    let title = placemark?.name.map { "\($0) 앞" } ?? "지도에서 고른 위치"
    let detail = [placemark?.thoroughfare, placemark?.subLocality, placemark?.locality].compactMap { $0 }.joined(separator: " · ")
    return LocationDescription(title: title, detail: detail)
  }
}
