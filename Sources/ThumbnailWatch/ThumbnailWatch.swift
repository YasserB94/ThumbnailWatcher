import AppKit
import Darwin
// The Swift Programming Language
// https://docs.swift.org/swift-book
import Foundation

/// Thumbnail extension process names monitored by the watcher.
public enum ThumbnailProcessName: String, CaseIterable {
  /// The Office thumbnail extension.
  case office = "OfficeThumbnailExtension"
  /// The web thumbnail extension.
  case web = "WebThumbnailExtension"
  /// Web thumbnail extension sub process
  case webContent = "WebThumbnailExtension Web Content"
}

/// Errors raised while monitoring thumbnail processes.
public enum ThumbnailWatcherError: Error, Equatable {
  /// The watcher is already monitoring processes.
  case alreadyStarted
  /// Sending SIGKILL failed with the given error number and process ID.
  case terminationFailed(Int32, pid_t)

  /// The interval is outside the allowed range of 1 to 60 seconds.
  case invalidInterval(Duration)

  /// The termination threshold is outside the allowed range of 5 to 20.
  case invalidTerminationThreshold(Int)
}

/// A record of a process targeted for termination.
public struct TerminatedProcess: Sendable, Codable {
  /// The process snapshot captured before termination.
  public let info: ProcessInfo
  /// The open file paths found before termination.
  public let filePaths: [String]
}

/// Monitors thumbnail extensions and terminates all matches when their count exceeds the configured limit.
public actor ThumbnailWatcher {
  /// Runs before each SIGKILL. Throwing stops monitoring before the signal is sent.
  public typealias OnBeforeTerminationCallback =
    @Sendable (_ incidentID: UUID, _ process: ProcessInfo, _ filePaths: [String]) throws -> Void

  private let onBeforeTerminationCallback: OnBeforeTerminationCallback?

  /// Receives the batch after the watcher finishes sending termination signals.
  public typealias OnTerminatedCallback =
    @Sendable (_ incidentID: UUID, _ processes: [TerminatedProcess]) async throws -> Void
  private let onTerminatedCallback: OnTerminatedCallback

  /// The maximum number of matching processes allowed before the watcher sends SIGKILL to all matches.
  private(set) var terminationThreshold: Int
  private let inspector: ProcessInspector
  private(set) var interval: Duration
  private var monitoringTask: Task<Void, Error>? = nil

  /// The latest matching processes, captured before any termination attempts.
  public private(set) var processesSnapshot: [ThumbnailWatch.ProcessInfo] = []

  /// Whether the monitoring task is still active.
  public var isWatching: Bool { self.monitoringTask != nil }

  public let processNames: [String]?

  /// Creates a watcher that waits `interval` between scans.
  ///
  /// - Parameter terminationThreshold: The maximum number of matches allowed (5–20). Defaults to 9.
  /// - Parameter interval: The delay between scans (1–60 seconds). Defaults to 5 seconds.
  /// - Parameter processNames: Track custom processes by name instead of the default: "OfficeThumbnailExtension","WebThumbnailExtension"
  /// - Throws: A ``ThumbnailWatcherError`` if either value is outside its allowed range.
  public init(
    onTerminated: @escaping OnTerminatedCallback,
    onBeforeTerminationCallback: OnBeforeTerminationCallback? = nil,
    inspector: ProcessInspector = ProcessInspector.shared,
    terminationThreshold: Int = 9,
    interval: Duration = .seconds(5),
    processNames: [String]? = nil
  ) throws {
    self.onTerminatedCallback = onTerminated
    self.onBeforeTerminationCallback = onBeforeTerminationCallback
    self.inspector = inspector
    self.interval = try Self.validatedInterval(interval)
    self.terminationThreshold = try Self.validatedThreshold(terminationThreshold)
    self.processNames = processNames
  }

  /// Sets the maximum number of matches allowed (5–20) starting with the next scan.
  public func setTerminationThreshold(_ threshold: Int = 9) throws {
    self.terminationThreshold = try Self.validatedThreshold(threshold)
  }

  /// Sets the delay between scans (1–60 seconds). Any wait in progress finishes first.
  public func setInterval(_ interval: Duration) throws {
    self.interval = try Self.validatedInterval(interval)
  }

  private static func validatedThreshold(_ threshold: Int) throws -> Int {
    guard (5...20).contains(threshold) else {
      throw ThumbnailWatcherError.invalidTerminationThreshold(threshold)
    }
    return threshold
  }

  private static func validatedInterval(_ interval: Duration) throws -> Duration {
    guard (Duration.seconds(1)...Duration.seconds(60)).contains(interval) else {
      throw ThumbnailWatcherError.invalidInterval(interval)
    }
    return interval
  }

  deinit {
    if let task = self.monitoringTask {
      task.cancel()
      self.monitoringTask = nil
    }
  }

  /// Starts monitoring and waits until stopped or an error occurs.
  public func start() async throws {
    guard false == self.isWatching else {
      throw ThumbnailWatcherError.alreadyStarted
    }

    // ensure if start ever finishes we clear the task
    defer {
      self.monitoringTask = nil
    }
    // Task that bubbles errors
    self.monitoringTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let self = self else { break }

        try await self.updateProcessesSnapshot()

        let incidentID = UUID()
        let terminated = try await self.handleSnapshotUpdate(incidentID: incidentID)
        if let terminated = terminated, terminated.count > 0 {
          try await self.onTerminatedCallback(incidentID, terminated)
        }
        try await Task.sleep(for: self.interval)
      }
    }
    // await the infinite loop
    try await self.monitoringTask?.value
  }

  /// Requests cancellation of the monitoring task.
  public func stop() {
    if let task = self.monitoringTask {
      task.cancel()
    }
  }

  /// Empties the current snapshot without stopping monitoring.
  public func clear() {
    self.processesSnapshot = []
  }

  private func updateProcessesSnapshot() throws {
    let pids = try self.inspector.listPIDs()
    var infos = [ThumbnailWatch.ProcessInfo]()

    for pid in pids {
      do {
        let info = try self.inspector.getInfo(pid: pid)
        if self.shouldIncludeProcess(info) {
          infos.append(info)
        }
      } catch let error as POSIXError {
        switch error.code {
        // man 2 intro
        // process killed or permission denied we skip
        case .ESRCH, .EPERM, .EACCES:
          continue
        default:
          throw error
        }
      }
    }
    self.processesSnapshot = infos
  }

  private func shouldIncludeProcess(_ process: ProcessInfo) -> Bool {
    if matchesName(process.name) { return true }
    guard let displayName = NSRunningApplication(processIdentifier: process.pid)?.localizedName
    else {
      return false
    }
    return matchesName(displayName)
  }

  private func matchesName(_ name: String) -> Bool {
    if let processNames { return processNames.contains(name) }
    return ThumbnailProcessName(rawValue: name) != nil
  }

  private func handleSnapshotUpdate(incidentID: UUID) throws -> [TerminatedProcess]? {
    guard self.processesSnapshot.count > self.terminationThreshold else {
      return nil
    }

    var terminatedProcesses = [TerminatedProcess]()

    for info in self.processesSnapshot {
      let files: [String]
      do {
        // Get the files for each process
        let descriptors = try self.inspector.getFileDescriptors(of: info.pid)
        files = self.inspector.getFilePaths(
          pid: info.pid,
          descriptors: descriptors
        )
      } catch let error as POSIXError where error.code == .ESRCH {
        // Process is already dead
        continue
      }

      try self.onBeforeTerminationCallback?(incidentID, info, files)

      guard try self.killProcess(info: info) else {
        continue
      }

      terminatedProcesses.append(TerminatedProcess(info: info, filePaths: files))
    }
    // Communicate
    return terminatedProcesses
  }

  private func killProcess(info: ProcessInfo) throws -> Bool {
    let pid = info.pid
    // man 2 kill
    guard pid > 0 else { throw POSIXError(.EINVAL) }

    // Guard - Check if the given info still belongs to the active pid
    let current: ProcessInfo
    do {
      current = try self.inspector.getInfo(pid: pid)
    } catch let error as POSIXError where error.code == .ESRCH {
      // Process is dead already
      return false
    }

    /// PID might be assigned to another process by now
    guard current.startTime == info.startTime,
      current.name == info.name,
      self.shouldIncludeProcess(current)
    else {
      return false
    }

    let res = Darwin.kill(pid, SIGKILL)

    guard res == 0 else {
      let err = errno
      guard let code = POSIXErrorCode(rawValue: err) else {
        throw ThumbnailWatcherError.terminationFailed(err, pid)
      }
      switch code {
      // Already dead
      case .ESRCH:
        return false
      default:
        throw POSIXError(code)
      }
    }
    return true
  }

}
