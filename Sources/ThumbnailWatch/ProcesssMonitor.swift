import Foundation

enum ProcessMonitorError: Error {
  case alreadyStarted
}

actor ProcessMonitor {
  private let inspector: ProcessInspector
  private let interval: Duration
  private let processNames: [String]
  private var monitoringTask: Task<Void, Error>? = nil

  private(set) var processesSnapshot: [ThumbnailWatch.ProcessInfo] = []

  var isMonitoring: Bool {
    self.monitoringTask != nil
  }

  init(
    inspector: ProcessInspector = ProcessInspector.shared,
    interval: Duration = .seconds(5),
    processNames: [String] = []
  ) {
    self.inspector = inspector
    self.interval = interval
    self.processNames = processNames
  }

  deinit {
    if let task = self.monitoringTask {
      task.cancel()
      self.monitoringTask = nil
    }
  }

  func start() throws {
    guard monitoringTask == nil else {
      throw ProcessMonitorError.alreadyStarted
    }
    self.monitoringTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let self = self else {
          break
        }
        do {
          try await self.updateProcessesSnapshot()
          try await Task.sleep(for: self.interval)
        } catch {
          await self.stop()
          throw error
        }
      }
    }
  }

  func stop() {
    if let task = self.monitoringTask {
      task.cancel()
      self.monitoringTask = nil
    }
  }

  private func filterProcessesByNames(processes: [ProcessInfo]) -> [ProcessInfo] {
    return processes.filter { info in
      return nil != processNames.first(where: { info.name.contains($0) })
    }
  }

  private func updateProcessesSnapshot() throws {
    let pids = try self.inspector.listPIDs()
    var infos = [ThumbnailWatch.ProcessInfo]()
    // get and update processinfos - rethrow any unexpected errors
    try pids.forEach { pid in
      do {
        infos.append(try self.inspector.getInfo(pid: pid))
      } catch let err as POSIXError {
        switch err.code {
        case .ESRCH:
          // process died
          return
        case .EPERM, .EACCES:
          // Permission denied
          return
        default:
          throw err
        }
      }
    }
    self.processesSnapshot = self.filterProcessesByNames(processes: infos)
  }
}
