import Foundation
import WayDomain

public enum TmapGroup: String, CaseIterable, Hashable, Sendable {
  case routes
  case pois
  case geocoding

  public var dailyLimit: Int {
    switch self {
    case .routes: 300
    case .pois, .geocoding: 2_000
    }
  }

  public var burst: Int {
    switch self {
    case .routes: 30
    case .pois, .geocoding: 100
    }
  }

  public var cacheMillis: Int64 {
    switch self {
    case .routes: 60_000
    case .pois, .geocoding: 600_000
    }
  }

  var label: String {
    switch self {
    case .routes: "TMAP 경로"
    case .pois: "TMAP 장소 검색"
    case .geocoding: "TMAP 주소 찾기"
    }
  }
}

public struct TmapQuota: Sendable {
  public enum Refusal: Hashable, Sendable {
    case day
    case burst
    case backoff
  }

  public nonisolated static let dayMillis: Int64 = 86_400_000
  public nonisolated static let kstOffsetMillis: Int64 = 9 * 3_600_000

  public let dailyLimit: Int
  public let burst: Int

  private var day: Int64 = .min
  private var used = 0
  private var exhausted = false
  private var tokens: Double
  private var refilledAt: Int64?
  private var backoffUntil: Int64 = .min

  public init(dailyLimit: Int, burst: Int) {
    self.dailyLimit = dailyLimit
    self.burst = burst
    tokens = Double(burst)
  }

  public init(_ group: TmapGroup) {
    self.init(dailyLimit: group.dailyLimit, burst: group.burst)
  }

  public static func kstDay(_ millis: Int64) -> Int64 {
    let shifted = millis + kstOffsetMillis
    let quotient = shifted / dayMillis
    return shifted % dayMillis < 0 ? quotient - 1 : quotient
  }

  public mutating func take(now: Int64, reserve: Int = 0) -> Refusal? {
    rollOver(now)
    if exhausted || used >= dailyLimit { return .day }
    if now < backoffUntil { return .backoff }
    if let refilledAt {
      tokens = min(Double(burst), tokens + Double(max(now - refilledAt, 0)) * Double(dailyLimit) / Double(Self.dayMillis))
    }
    refilledAt = now
    if tokens < 1 + Double(max(reserve, 0)) { return .burst }
    tokens -= 1
    used += 1
    return nil
  }

  public mutating func exhaust(now: Int64) {
    rollOver(now)
    exhausted = true
  }

  public mutating func backOff(now: Int64, millis: Int64) {
    backoffUntil = max(backoffUntil, now + millis)
  }

  public func usedToday(now: Int64) -> Int {
    Self.kstDay(now) == day ? used : 0
  }

  private mutating func rollOver(_ now: Int64) {
    let today = Self.kstDay(now)
    guard today != day else { return }
    day = today
    used = 0
    exhausted = false
  }
}

public struct TtlCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
  public nonisolated static var defaultMaxEntries: Int { 200 }

  public let maxEntries: Int

  private struct Entry: Sendable {
    let value: Value
    let expiresAt: Int64
    let order: UInt64
  }

  private var entries: [Key: Entry] = [:]
  private var counter: UInt64 = 0

  public init(maxEntries: Int = TtlCache.defaultMaxEntries) {
    self.maxEntries = max(maxEntries, 1)
  }

  public var count: Int { entries.count }

  public mutating func value(for key: Key, now: Int64) -> Value? {
    guard let entry = entries[key] else { return nil }
    guard now < entry.expiresAt else {
      entries[key] = nil
      return nil
    }
    return entry.value
  }

  public mutating func put(_ value: Value, for key: Key, ttlMillis: Int64, now: Int64) {
    if entries[key] == nil, entries.count >= maxEntries {
      entries = entries.filter { now < $0.value.expiresAt }
      if entries.count >= maxEntries, let oldest = entries.min(by: { $0.value.order < $1.value.order })?.key {
        entries[oldest] = nil
      }
    }
    counter += 1
    entries[key] = Entry(value: value, expiresAt: now + ttlMillis, order: counter)
  }

  public mutating func removeAll() {
    entries.removeAll()
  }
}

enum TmapCacheKey: Hashable, Sendable {
  case car(detail: TmapRouteDetail, option: Int, cells: [Int64])
  case pedestrian(cells: [Int64])
  case pois(keyword: String, center: [Int64]?, count: Int)
  case address(cells: [Int64])

  static let routeOriginGridDegrees = 0.0005
  static let routeDestinationGridDegrees = 0.00005
  static let poiCenterGridDegrees = 0.01
  static let addressGridDegrees = 0.0001

  static func cells(_ points: [LatLng], grid: Double) -> [Int64] {
    points.flatMap { [Int64(($0.latitude / grid).rounded()), Int64(($0.longitude / grid).rounded())] }
  }

  static func routeCells(from: LatLng, to: LatLng) -> [Int64] {
    cells([from], grid: routeOriginGridDegrees) + cells([to], grid: routeDestinationGridDegrees)
  }
}

actor TmapState {
  private var disabled = false
  private var quotas: [TmapGroup: TmapQuota]
  private var cache = TtlCache<TmapCacheKey, any Sendable>()
  private var lastLogged: [String: Int64] = [:]

  init() {
    quotas = Dictionary(uniqueKeysWithValues: TmapGroup.allCases.map { ($0, TmapQuota($0)) })
  }

  var isDisabled: Bool { disabled }

  func disable() {
    disabled = true
    cache.removeAll()
  }

  func take(_ group: TmapGroup, now: Int64, reserve: Int = 0) -> TmapQuota.Refusal? {
    quotas[group, default: TmapQuota(group)].take(now: now, reserve: reserve)
  }

  func exhaust(_ group: TmapGroup, now: Int64) {
    quotas[group, default: TmapQuota(group)].exhaust(now: now)
  }

  func backOff(_ group: TmapGroup, now: Int64, millis: Int64) {
    quotas[group, default: TmapQuota(group)].backOff(now: now, millis: millis)
  }

  func usedToday(_ group: TmapGroup, now: Int64) -> Int {
    quotas[group]?.usedToday(now: now) ?? 0
  }

  func cached<V: Sendable>(_ key: TmapCacheKey, now: Int64) -> TmapResult<V>? {
    cache.value(for: key, now: now) as? TmapResult<V>
  }

  func remember<V: Sendable>(_ result: TmapResult<V>, for key: TmapCacheKey, ttlMillis: Int64, now: Int64) {
    cache.put(result, for: key, ttlMillis: ttlMillis, now: now)
  }

  var cacheCount: Int { cache.count }

  func shouldLog(_ reason: String, now: Int64, everyMillis: Int64) -> Bool {
    if let last = lastLogged[reason], now - last < everyMillis { return false }
    lastLogged[reason] = now
    return true
  }
}
