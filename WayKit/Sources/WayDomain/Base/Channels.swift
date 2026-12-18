@MainActor
public final class Subscription {
  private var onCancel: (@MainActor () -> Void)?

  public init(_ onCancel: @escaping @MainActor () -> Void) {
    self.onCancel = onCancel
  }

  public static func empty() -> Subscription { Subscription {} }

  public func cancel() {
    let action = onCancel
    onCancel = nil
    action?()
  }
}

@MainActor
public final class EventChannel<Value> {
  private var handlers: [(id: Int, handle: @MainActor (Value) -> Void)] = []
  private var nextId = 0

  public init() {}

  public var hasSubscribers: Bool { !handlers.isEmpty }

  public func subscribe(_ handle: @escaping @MainActor (Value) -> Void) -> Subscription {
    let id = nextId
    nextId += 1
    handlers.append((id, handle))
    return Subscription { [weak self] in self?.handlers.removeAll { $0.id == id } }
  }

  public func send(_ value: Value) {
    for handler in handlers {
      handler.handle(value)
    }
  }
}

public struct Feed<Value>: Sendable {
  public typealias Emit = @MainActor (Value) -> Void
  public typealias Failure = @MainActor (any Error) -> Void

  private let start: @Sendable @MainActor (@escaping Emit, @escaping Failure) -> Subscription

  public init(_ start: @escaping @Sendable @MainActor (@escaping Emit, @escaping Failure) -> Subscription) {
    self.start = start
  }

  @MainActor
  public func observe(_ emit: @escaping Emit, failure: @escaping Failure = { _ in }) -> Subscription {
    start(emit, failure)
  }

  public func map<T>(_ transform: @escaping @Sendable (Value) -> T) -> Feed<T> {
    let start = self.start
    return Feed<T> { emit, failure in start({ emit(transform($0)) }, failure) }
  }
}

extension Feed where Value: Equatable {
  public func removeDuplicates() -> Feed<Value> {
    let start = self.start
    return Feed { emit, failure in
      let last = LastValue<Value>()
      return start(
        { value in
          if last.value == value { return }
          last.value = value
          emit(value)
        },
        failure
      )
    }
  }
}

@MainActor
private final class LastValue<Value> {
  var value: Value?
}

@MainActor
public final class ValueChannel<Value: Equatable> {
  private var observers: [(id: Int, emit: Feed<Value>.Emit, failure: Feed<Value>.Failure)] = []
  private var nextId = 0

  public var value: Value {
    didSet {
      guard value != oldValue else { return }
      for observer in observers {
        observer.emit(value)
      }
    }
  }

  public init(_ value: Value) {
    self.value = value
  }

  public var feed: Feed<Value> {
    Feed { [weak self] emit, failure in
      guard let self else { return Subscription.empty() }
      let id = self.nextId
      self.nextId += 1
      self.observers.append((id, emit, failure))
      emit(self.value)
      return Subscription { [weak self] in self?.observers.removeAll { $0.id == id } }
    }
  }

  public func fail(_ error: any Error) {
    let current = observers
    observers.removeAll()
    for observer in current {
      observer.failure(error)
    }
  }
}
