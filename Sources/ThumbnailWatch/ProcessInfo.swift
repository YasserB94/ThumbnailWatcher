import Darwin

/// A snapshot of a process and its resource usage.
public struct ProcessInfo: Identifiable, Sendable, Codable {
  /// The process identifier, equal to ``pid``.
  public var id: pid_t { self.pid }

  /// The process identifier assigned by the system.
  public let pid: pid_t
  /// The parent process identifier.
  public let parentPID: pid_t

  /// The process name reported by the system.
  public let name: String
  /// The raw BSD process status.
  public let status: UInt32
  /// The BSD process state, or `nil` for an unknown status.
  public var bsdStatus: Self.BsdStatusCode? { Self.BsdStatusCode(status: self.status) }
  /// The process start time in seconds since the Unix epoch.
  public let startTime: UInt64

  /// Resident memory in bytes.
  public let memUsage: UInt64
  /// Virtual address space in bytes.
  public let virtMemUsage: UInt64

  /// CPU time spent in user mode, in Mach time units.
  public let userCPUTime: UInt64
  /// CPU time spent in kernel mode, in Mach time units.
  public let sysCPUTime: UInt64

  /// The number of threads in the process.
  public let threadCount: Int32
  /// The number of open file descriptors.
  public let openFileCount: UInt32

  /// The BSD states a process can occupy.
  public enum BsdStatusCode: Int {
    /// The system is creating the process.
    case beingCreated = 1
    /// The process is running or ready to run.
    case running = 2
    /// The process is waiting for an event.
    case sleeping = 3
    /// The process is suspended.
    case stopped = 4
    /// The process has exited but hasn't been reaped.
    case zombie = 5

    /// Creates a state from a BSD status, returning `nil` for unknown values.
    public init?(status: UInt32) {
      self.init(rawValue: Int(status))
    }
  }
}
