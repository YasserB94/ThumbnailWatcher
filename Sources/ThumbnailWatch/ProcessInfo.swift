import Darwin

public struct ProcessInfo: Identifiable, Sendable, Codable {
  public var id: pid_t { self.pid }

  public let pid: pid_t
  public let parentPID: pid_t

  public let name: String
  public let status: UInt32
  public var bsdStatus: Self.BsdStatusCode? { Self.BsdStatusCode(status: self.status) }
  /// epoch - seconds since 01011970
  public let startTime: UInt64

  /// memory in ram in bytes
  public let memUsage: UInt64
  /// total memory space reserved
  public let virtMemUsage: UInt64

  /// cpu time spent in process's code (mach time units)
  public let userCPUTime: UInt64
  /// cpu time spent in kernal for program (mach time)
  public let sysCPUTime: UInt64

  public let threadCount: Int32
  public let openFileCount: UInt32

  public enum BsdStatusCode: Int {
    case beingCreated = 1
    case running = 2
    case sleeping = 3
    case stopped = 4
    case zombie = 5

    public init?(status: UInt32) {
      self.init(rawValue: Int(status))
    }
  }
}
