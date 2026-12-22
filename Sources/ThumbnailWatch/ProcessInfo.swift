import Darwin

struct ProcessInfo: Identifiable, Sendable {
  var id: pid_t { self.pid }

  let pid: pid_t
  let parentPID: pid_t

  let name: String
  let status: UInt32
  var bsdStatus: Self.BsdStatusCode? { Self.BsdStatusCode(status: self.status) }
  /// epoch - seconds since 01011970
  let startTime: UInt64

  /// memory in ram in bytes
  let memUsage: UInt64
  /// total memory space reserved
  let virtMemUsage: UInt64

  /// cpu time spent in process's code (mach time units)
  let userCPUTime: UInt64
  /// cpu time spent in kernal for program (mach time)
  let sysCPUTime: UInt64

  let threadCount: Int32
  let openFileCount: UInt32

  enum BsdStatusCode: Int {
    case beingCreated = 1
    case running = 2
    case sleeping = 3
    case stopped = 4
    case zombie = 5

    init?(status: UInt32) {
      self.init(rawValue: Int(status))
    }
  }
}
