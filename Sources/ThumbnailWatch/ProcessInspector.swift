import Darwin

enum ProcessInspectorError: Error {
  case noPIDsFound
  case sysCallFailed(Int32)
  case pidNotFound
}

struct ProcessInspector {
  static let shared = ProcessInspector()
  func listPIDs() throws -> [pid_t] {
    let count = proc_listallpids(nil, 0)
    guard count >= 0 else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }
    guard count > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    // Allocate buffer to hold Ids
    var pids = [pid_t](repeating: 0, count: Int(count))

    // Populate buffer
    let actualCount = pids.withUnsafeMutableBytes {
      proc_listallpids($0.baseAddress, Int32($0.count))
    }

    guard actualCount >= 0 else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    guard actualCount > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    // Remove empty space from buffer
    let populated = pids.prefix(Int(actualCount))

    return Array(populated)
  }

  func getName(pid: pid_t) throws -> String {
    // Allocate
    var buf = [CChar](repeating: 0, count: 256)
    let res = proc_name(pid, &buf, UInt32(buf.count))

    guard res > 0 else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }
    let bytes = buf.map { UInt8(bitPattern: $0) }
    return self.decodeCString(bytes: bytes)
  }

  func getInfo(pid: pid_t) throws -> ProcessInfo {
    // Allocate
    var info = proc_taskallinfo()
    let size = Int32(MemoryLayout<proc_taskallinfo>.size)
    // Populate
    let res = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size)

    guard res == size else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    var bsd = info.pbsd

    // Get name
    let nameBytes = withUnsafeBytes(of: &bsd.pbi_name) { Array($0) }
    let name = self.decodeCString(bytes: nameBytes)

    let task = info.ptinfo

    return ProcessInfo(
      pid: pid_t(bsd.pbi_pid),
      parentPID: pid_t(bsd.pbi_ppid),
      name: name,
      status: bsd.pbi_status,
      startTime: bsd.pbi_start_tvsec,
      memUsage: task.pti_resident_size,
      virtMemUsage: task.pti_virtual_size,
      userCPUTime: task.pti_total_user,
      sysCPUTime: task.pti_total_system,
      threadCount: task.pti_threadnum,
      openFileCount: bsd.pbi_nfiles
    )
  }

  private func decodeCString(bytes: [UInt8]) -> String {
    // Remove empty bytes
    let populated = bytes.prefix { $0 != 0 }
    return String(decoding: populated, as: UTF8.self)
  }
}
