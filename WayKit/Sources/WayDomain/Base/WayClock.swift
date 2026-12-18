import Foundation

public protocol WayClock: Sendable {
  func now() -> Int64

  @MainActor
  func sleep(milliseconds: Int64) async throws
}

public struct SystemClock: WayClock {
  public init() {}

  public func now() -> Int64 {
    Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
  }

  @MainActor
  public func sleep(milliseconds: Int64) async throws {
    guard milliseconds > 0 else {
      try Task.checkCancellation()
      return
    }
    try await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
  }
}

extension TimeZone {
  public static let seoul = TimeZone(identifier: "Asia/Seoul")!
}
