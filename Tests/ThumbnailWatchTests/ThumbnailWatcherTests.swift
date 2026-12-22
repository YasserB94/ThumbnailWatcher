import Testing

@testable import ThumbnailWatch

@Suite
struct ThumbnailWatcherTests {
  private let watcher = ThumbnailWatcher(onTerminated: { _ in }, terminationThreshold: .max)

  /// Helper since start never stops we ensure we terminate it ourselves
  private func withRunningWatcher(_ check: () async -> Void) async throws {
    let task = Task { try await watcher.start() }
    let deadline = ContinuousClock.now + .seconds(2)
    while !(await watcher.isWatching) {
      guard ContinuousClock.now < deadline else {
        task.cancel()
        await watcher.stop()
        Issue.record("Watcher did not start within two seconds")
        return
      }
      await Task.yield()
    }

    await check()
    await watcher.stop()
    do {
      try await task.value
    } catch is CancellationError {
      // stop() interrupted the wait between scans.
    }
  }

  @Test func start() async throws {
    try await withRunningWatcher {
      #expect(await watcher.isWatching)
    }
  }

  @Test func startWhilstRunningThrows() async throws {
    try await withRunningWatcher {
      await #expect(throws: ThumbnailWatcherError.alreadyStarted) {
        try await watcher.start()
      }
    }
  }

  @Test func stop() async throws {
    try await withRunningWatcher {}
    #expect(await watcher.isWatching == false)
  }

  @Test func restart() async throws {
    try await withRunningWatcher {}
    try await withRunningWatcher {
      #expect(await watcher.isWatching)
    }
  }

  @Test func stopWithoutStarting() async {
    await watcher.stop()
    #expect(await watcher.isWatching == false)
  }
}
