@MainActor
public protocol Navigator: AnyObject, Sendable {
  func currentLocation() async -> LatLng?

  func preview(destination: LatLng, name: String) async throws -> RoutePreview

  func startGuidance(destination: LatLng, name: String, address: String) async throws

  var events: EventChannel<NavEvent> { get }

  func stopGuidance()

  func handOver(destination: LatLng, name: String, address: String) async throws

  func openNavi() throws
}

extension Navigator {
  public func openNavi() throws {}
}

@MainActor
public protocol BoardingSensor: AnyObject, Sendable {
  var available: Bool? { get }

  var boardings: EventChannel<Int64> { get }
}

@MainActor
public protocol PassengerMessenger: AnyObject, Sendable {
  func send(to passenger: Contact, text: PassengerText) async throws
}
