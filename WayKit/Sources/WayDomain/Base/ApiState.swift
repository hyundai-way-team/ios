import Foundation

public struct FailState: Equatable, Sendable {
  public let code: Int
  public let message: String

  public init(code: Int, message: String) {
    self.code = code
    self.message = message
  }
}

public struct ApiFailure: Error, Equatable, LocalizedError {
  public let failState: FailState

  public init(_ failState: FailState) {
    self.failState = failState
  }

  public var errorDescription: String? { failState.message }
}

public enum ApiState<T> {
  case success(T)
  case fail(FailState)

  public func map<R>(_ transform: (T) -> R) -> ApiState<R> {
    switch self {
    case .success(let data): .success(transform(data))
    case .fail(let failState): .fail(failState)
    }
  }

  public var value: T? {
    if case .success(let data) = self { return data }
    return nil
  }

  public func get() throws -> T {
    switch self {
    case .success(let data): return data
    case .fail(let failState): throw ApiFailure(failState)
    }
  }
}

extension ApiState: Sendable where T: Sendable {}
extension ApiState: Equatable where T: Equatable {}
