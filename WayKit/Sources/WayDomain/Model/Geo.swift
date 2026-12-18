import Foundation

public struct LatLng: Hashable, Codable, Sendable {
  public let latitude: Double
  public let longitude: Double

  public init(_ latitude: Double, _ longitude: Double) {
    self.latitude = latitude
    self.longitude = longitude
  }
}

public enum Geo {
  static let earthRadiusMeters = 6_371_000.0

  static func radians(_ degrees: Double) -> Double { degrees * 0.017453292519943295 }

  static func degrees(_ radians: Double) -> Double { radians * 57.29577951308232 }

  public static func distanceMeters(_ a: LatLng, _ b: LatLng) -> Double {
    let dLat = radians(b.latitude - a.latitude)
    let dLng = radians(b.longitude - a.longitude)
    let h = pow(sin(dLat / 2), 2) + cos(radians(a.latitude)) * cos(radians(b.latitude)) * pow(sin(dLng / 2), 2)
    return 2 * earthRadiusMeters * asin(sqrt(h))
  }

  public static func lerp(_ a: LatLng, _ b: LatLng, _ t: Double) -> LatLng {
    LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t)
  }

  public static func pathLengthMeters(_ path: [LatLng]) -> Double {
    zip(path, path.dropFirst()).reduce(0.0) { $0 + distanceMeters($1.0, $1.1) }
  }

  public static func pointAlong(_ path: [LatLng], meters: Double) -> LatLng {
    precondition(!path.isEmpty, "빈 경로")
    var left = max(meters, 0.0)
    for (a, b) in zip(path, path.dropFirst()) {
      let d = distanceMeters(a, b)
      if left <= d { return d == 0.0 ? a : lerp(a, b, left / d) }
      left -= d
    }
    return path[path.count - 1]
  }

  public static func distanceToPathMeters(_ p: LatLng, _ path: [LatLng]) -> Double {
    switch path.count {
    case 0: return .infinity
    case 1: return distanceMeters(p, path[0])
    default: return zip(path, path.dropFirst()).map { distanceToSegmentMeters(p, $0, $1) }.min()!
    }
  }

  public static func offsetMeters(_ origin: LatLng, _ p: LatLng) -> (x: Double, y: Double) {
    let x = radians(p.longitude - origin.longitude) * cos(radians(origin.latitude)) * earthRadiusMeters
    let y = radians(p.latitude - origin.latitude) * earthRadiusMeters
    return (x, y)
  }

  public static func circle(_ center: LatLng, radiusMeters: Double, steps: Int = 24) -> [LatLng] {
    (0...steps).map { i in
      let a = 2 * Double.pi * Double(i % steps) / Double(steps)
      return offset(center, east: radiusMeters * cos(a), north: radiusMeters * sin(a))
    }
  }

  public static func offset(_ origin: LatLng, east: Double, north: Double) -> LatLng {
    LatLng(
      origin.latitude + degrees(north / earthRadiusMeters),
      origin.longitude + degrees(east / (earthRadiusMeters * cos(radians(origin.latitude))))
    )
  }

  private static func distanceToSegmentMeters(_ p: LatLng, _ a: LatLng, _ b: LatLng) -> Double {
    let (ax, ay) = offsetMeters(p, a)
    let (bx, by) = offsetMeters(p, b)
    let dx = bx - ax
    let dy = by - ay
    let len2 = dx * dx + dy * dy
    let t = len2 == 0.0 ? 0.0 : min(max(((-ax) * dx + (-ay) * dy) / len2, 0.0), 1.0)
    return hypot(ax + t * dx, ay + t * dy)
  }
}

extension Double {
  public func roundedInt() -> Int { Int(rounded()) }
}
