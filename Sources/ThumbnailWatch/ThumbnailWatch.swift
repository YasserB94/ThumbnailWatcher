import Darwin
// The Swift Programming Language
// https://docs.swift.org/swift-book
import Foundation

public enum ThumbnailProcessName: String, CaseIterable {
  case office = "OfficeThumbnailExtension"
  case web = "WebThumbnailExtension"
}

public enum ThumbnailWatcherError: Error, Equatable {
  case alreadyStarted
  case termniationFailed(Int32, pid_t)
}

public struct TerminatedProcess: Sendable, Codable {
  public let info: ProcessInfo
  public let filePaths: [String]
}

public actor ThumbnailWatcher {
  public typealias OnBeforeTerminationCallback =
    @Sendable (_ process: ProcessInfo, _ filePaths: [String]) throws -> Void

  private let onBeforeTerminationCallback: OnBeforeTerminationCallback?

  public typealias OnTerminatedCallback =
    @Sendable (_ processes: [TerminatedProcess]) async throws -> Void
  private let onTerminatedCallback: OnTerminatedCallback

  public static let processTreshold = 5
  private let inspector: ProcessInspector
  private let interval: Duration
  private var monitoringTask: Task<Void, Error>? = nil

  public private(set) var processesSnapshot: [ThumbnailWatch.ProcessInfo] = []

  public var isWatching: Bool { self.monitoringTask != nil }

  public init(
    onTerminated: @escaping OnTerminatedCallback,
    onBeforeTerminationCallback: OnBeforeTerminationCallback? = nil,
    inspector: ProcessInspector = ProcessInspector.shared,
    interval: Duration = .seconds(5)
  ) {
    self.onTerminatedCallback = onTerminated
    self.onBeforeTerminationCallback = onBeforeTerminationCallback
    self.inspector = inspector
    self.interval = interval
  }

  deinit {
    if let task = self.monitoringTask {
      task.cancel()
      self.monitoringTask = nil
    }
  }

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
        let terminated = try await self.handleSnapshotUpdate()
        if let terminated = terminated, terminated.count > 0 {
          try await self.onTerminatedCallback(terminated)
        }
        try await Task.sleep(for: self.interval)
      }
    }
    // await the infinite loop
    try await self.monitoringTask?.value
  }

  public func stop() {
    if let task = self.monitoringTask {
      task.cancel()
    }
  }

  public func clear() {
    self.processesSnapshot = []
  }

  private func updateProcessesSnapshot() throws {
    let pids = try self.inspector.listPIDs()
    var infos = [ThumbnailWatch.ProcessInfo]()

    for pid in pids {
      do {
        let info = try self.inspector.getInfo(pid: pid)
        guard ThumbnailProcessName(rawValue: info.name) != nil else {
          continue
        }
        infos.append(info)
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

  private func handleSnapshotUpdate() throws -> [TerminatedProcess]? {
    guard self.processesSnapshot.count > Self.processTreshold else {
      return nil
    }
    var terminatedProcesses = [TerminatedProcess]()
    for info in self.processesSnapshot {
      // Get the files for each process
      let files = try self.inspector.getFilePaths(
        pid: info.pid,
        descriptors: try self.inspector.getFileDescriptors(of: info.pid)
      )
      terminatedProcesses.append(TerminatedProcess(info: info, filePaths: files))
      try self.onBeforeTerminationCallback?(info, files)
      try self.killProcess(pid: info.pid)
    }
    // Communicate
    return terminatedProcesses
  }

  private func terminateProcess(process: ProcessInfo) throws -> [String] {
    let descriptors = try self.inspector.getFileDescriptors(of: process.pid)
    let files = try self.inspector.getFilePaths(pid: process.pid, descriptors: descriptors)
    return files
  }

  private func killProcess(pid: pid_t) throws {
    // man 2 kill
    guard pid > 0 else { throw POSIXError(.EINVAL) }
    let res = Darwin.kill(pid, SIGKILL)

    guard res == 0 else {
      let err = errno
      guard let code = POSIXErrorCode(rawValue: err) else {
        throw ThumbnailWatcherError.termniationFailed(err, pid)
      }
      switch code {
      // Already dead
      case .ESRCH:
        return
      default:
        throw POSIXError(code)
      }
    }
  }

}
