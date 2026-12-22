import Foundation
import Testing

@testable import ThumbnailWatch

@Suite
struct ThumbnailWatcherTests {
  // NOTE: To teston system - add update ThbuymnailPOrocessNAme Enum
  // @Test func debugWatcher() async throws {
  //   let watcher = ThumbnailWatcher(
  //     onTerminated: { processes in
  //       print("Terminated \(processes.count) processes")
  //     }
  //   )
  //
  //   try await watcher.start()
  //
  //   print("Watcher started")
  //
  //   try await Task.sleep(for: .seconds(60))
  //
  //   await watcher.stop()
  //
  //   print("Watcher stopped")
  // }

  @Test func start() async throws {
    let watcher = ThumbnailWatcher(onTerminated: { _ in })

    try await watcher.start()
    #expect(await watcher.isWatching)

    await watcher.stop()
  }

  @Test func startWhilstRunningThrows() async throws {
    let watcher = ThumbnailWatcher(onTerminated: { _ in })

    try await watcher.start()

    await #expect(throws: ThumbnailWatcherError.alreadyStarted) {
      try await watcher.start()
    }

    await watcher.stop()
  }

  @Test func stop() async throws {
    let watcher = ThumbnailWatcher(onTerminated: { _ in })

    try await watcher.start()
    await watcher.stop()

    #expect(await watcher.isWatching == false)
    #expect(await watcher.processesSnapshot.isEmpty)
  }

  @Test func restart() async throws {
    let watcher = ThumbnailWatcher(onTerminated: { _ in })

    try await watcher.start()
    await watcher.stop()

    try await watcher.start()
    #expect(await watcher.isWatching)

    await watcher.stop()
  }

  @Test func stopWithoutStarting() async {
    let watcher = ThumbnailWatcher(onTerminated: { _ in })

    await watcher.stop()

    #expect(await watcher.isWatching == false)
  }
}
