import Foundation
import WayDomain

public final class ManualClock: WayClock, @unchecked Sendable {
  private let lock = NSLock()
  private var current: Int64

  @MainActor private var sleepers: [Sleeper] = []
  @MainActor private var nextId = 0

  private struct Sleeper {
    let id: Int
    let deadline: Int64
    let continuation: CheckedContinuation<Void, any Error>
  }

  public init(startMillis: Int64 = 0) {
    current = startMillis
  }

  public func now() -> Int64 {
    lock.lock()
    defer { lock.unlock() }
    return current
  }

  private func set(_ millis: Int64) {
    lock.lock()
    current = max(current, millis)
    lock.unlock()
  }

  @MainActor
  public func sleep(milliseconds: Int64) async throws {
    guard milliseconds > 0 else {
      try Task.checkCancellation()
      return
    }
    let deadline = now() + milliseconds
    let id = nextId
    nextId += 1
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
      }
    } onCancel: {
      Task { @MainActor in self.cancel(id) }
    }
  }

  @MainActor
  private func cancel(_ id: Int) {
    guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
    sleepers.remove(at: index).continuation.resume(throwing: CancellationError())
  }

  @MainActor
  private func wakeEarliest(where due: (Int64) -> Bool) async -> Bool {
    let candidates = sleepers.enumerated().filter { due($0.element.deadline) }
    guard let first = candidates.min(by: { ($0.element.deadline, $0.element.id) < ($1.element.deadline, $1.element.id) }) else { return false }
    let sleeper = sleepers.remove(at: first.offset)
    set(sleeper.deadline)
    sleeper.continuation.resume()
    await drainMainActor()
    return true
  }

  @MainActor
  public func advance(by millis: Int64) async {
    await drainMainActor()
    let target = now() + millis
    while await wakeEarliest(where: { $0 < target }) {}
    set(target)
  }

  @MainActor
  public func runCurrent() async {
    await drainMainActor()
    let now = self.now()
    while await wakeEarliest(where: { $0 <= now }) {}
    await drainMainActor()
  }

  @MainActor
  public var pendingSleeps: Int { sleepers.count }
}

@MainActor
public func drainMainActor() async {
  for _ in 0..<64 {
    await Task.yield()
  }
}
