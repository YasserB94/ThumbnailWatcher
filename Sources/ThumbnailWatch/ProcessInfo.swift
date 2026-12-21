import Darwin
import Foundation

struct ProcessInfo: Identifiable {
  var id: pid_t { self.pid }

  let pid: pid_t
  let parentPID: pid_t

  let name: String
  let status: UInt32
  let startTime: UInt64

  let memUsage: UInt64
  let virtMemUsage: UInt64

  let userCPUTime: UInt64
  let sysCPUTime: UInt64

  let threadCount: Int32
  let openFileCount: UInt32

}
