import Foundation
import Observation
import OSLog
import WayDomain

/// 픽업 준비 화면의 지도를 무엇으로 그릴지
public enum PickupMapEngine: Sendable, Equatable {
  case tmap
  case mapKit
}

public enum TmapMapSDK {
  /// tools/tmap/install_map_sdk.sh 로 TMAP 지도 SDK 를 넣고 빌드했는지
  #if canImport(TMapSDK)
  public static let isLinked = true
  #else
  public static let isLinked = false
  #endif
}

/// 앱이 켜져 있는 동안 TMAP 지도를 쓸지 기억합니다.
/// SDK 가 있고 키가 있을 때만 TMAP 지도를 쓰고, 한 번 실패하면 앱을 다시 켤 때까지 Apple 지도를 씁니다.
@MainActor
@Observable
public final class TmapMapSession {
  public enum Failure: String, Sendable, Equatable {
    /// SKTMapApikeyFailed
    case authFailed
    /// loadTimeout 안에 mapViewDidFinishLoadingMap 이 오지 않음
    case loadTimedOut
  }

  public static let loadTimeout: Duration = .seconds(5)

  /// SDK 가 없거나 키가 비어 있으면 nil
  public let appKey: String?
  public private(set) var failure: Failure?
  @ObservationIgnored private let log: @Sendable (String) -> Void

  public init(appKey: String?, sdkLinked: Bool = TmapMapSDK.isLinked, log: @escaping @Sendable (String) -> Void = TmapMapSession.osLog) {
    let key = appKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.appKey = sdkLinked && !key.isEmpty ? key : nil
    self.log = log
  }

  public var engine: PickupMapEngine {
    appKey != nil && failure == nil ? .tmap : .mapKit
  }

  /// 처음 실패한 까닭만 남깁니다
  public func fail(_ failure: Failure) {
    guard appKey != nil, self.failure == nil else { return }
    self.failure = failure
    switch failure {
    case .authFailed: log("TMAP 지도 키 인증 실패. 앱을 다시 켤 때까지 Apple 지도를 씁니다")
    case .loadTimedOut: log("TMAP 지도가 \(Self.loadTimeout.components.seconds)초 안에 뜨지 않음. 앱을 다시 켤 때까지 Apple 지도를 씁니다")
    }
  }

  public static let osLog: @Sendable (String) -> Void = { message in
    Logger(subsystem: "com.kscho.way.ios", category: "tmap").notice("\(message, privacy: .public)")
  }
}

/// TMAP 지도 하나가 뜨기까지 지켜봅니다. 지도 화면마다 하나씩 만듭니다.
@MainActor
public final class TmapMapLoad {
  public private(set) var isLoaded = false
  private let session: TmapMapSession
  private var timer: Task<Void, Never>?

  public init(session: TmapMapSession) {
    self.session = session
  }

  /// 키를 넣은 뒤 부릅니다. timeout 안에 loaded() 가 없으면 세션에 실패를 남깁니다.
  @discardableResult
  public func start(
    timeout: Duration = TmapMapSession.loadTimeout,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) -> Task<Void, Never> {
    timer?.cancel()
    let timer = Task { [weak self] in
      do { try await sleep(timeout) } catch { return }
      guard !Task.isCancelled else { return }
      self?.timedOut()
    }
    self.timer = timer
    return timer
  }

  /// mapViewDidFinishLoadingMap
  public func loaded() {
    isLoaded = true
    stop()
  }

  /// SKTMapApikeyFailed. 이미 뜬 지도라도 Apple 지도로 바꿉니다
  public func authFailed() {
    stop()
    session.fail(.authFailed)
  }

  public func timedOut() {
    guard !isLoaded else { return }
    timer = nil
    session.fail(.loadTimedOut)
  }

  /// 지도가 화면에서 빠짐. 뜨기 전에 빠졌으면 실패로 보지 않습니다
  public func stop() {
    timer?.cancel()
    timer = nil
  }
}

/// 픽업 지도 카메라. MapKit 쪽과 같이 핀을 가운데 두고 남북·동서 400m 를 보여 줍니다
public enum PickupMapCamera {
  public static let spanMeters = 400.0

  public static func bounds(around center: LatLng, spanMeters: Double = spanMeters) -> (southWest: LatLng, northEast: LatLng) {
    let halfLatitude = spanMeters / 2 / 6_371_000 * 180 / .pi
    let halfLongitude = halfLatitude / max(cos(center.latitude * .pi / 180), 0.01)
    return (
      LatLng(center.latitude - halfLatitude, center.longitude - halfLongitude),
      LatLng(center.latitude + halfLatitude, center.longitude + halfLongitude)
    )
  }
}
