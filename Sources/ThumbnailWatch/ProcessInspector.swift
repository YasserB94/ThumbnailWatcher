import Darwin

enum ProcessInspectorError: Error {
  case noPIDsFound
  case sysCallFailed(Int32)
  case pidNotFound
  case unexpectedSysResult(String?)
}

struct ProcessInspector {
  static let shared = ProcessInspector()

  // Extra headroom in memory buffers created when requesting process info
  // we often need to check howmuch memory we need to allocate, though between allocation and retrieval
  // there could be changes to the info. thus we add some headroom ensuring there is enough space in the buffer
  private static let bufferHeadroom = 128

  func listPIDs() throws -> [pid_t] {
    // get amount of running processes so we can allocate enough memory
    let estPidCount = proc_listallpids(nil, 0)

    guard estPidCount >= 0 else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    guard estPidCount > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    var pidsBuffer = [pid_t](repeating: 0, count: Int(estPidCount) + Self.bufferHeadroom)

    // C needs the size of allocated pids array -> num slots * slotsize
    let pidsBufferSizeInBytes = Int32(pidsBuffer.count * MemoryLayout<pid_t>.stride)

    // write all pids into buffer -> returns total written PIDS
    let pidCount = proc_listallpids(&pidsBuffer, pidsBufferSizeInBytes)

    guard pidCount >= 0 else {
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    guard pidCount > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    return Array(
      // Drop any trailing space from the buffer
      pidsBuffer.prefix(Int(pidCount))
    )
  }

  func getName(pid: pid_t) throws -> String {
    // kernel names are <=32bytes ?
    var nameBuffer = [CChar](repeating: 0, count: 64)
    let nameLength = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))

    guard nameLength > 0 else {
      if errno == ESRCH {
        throw ProcessInspectorError.pidNotFound
      }
      throw ProcessInspectorError.sysCallFailed(errno)
    }
    // convet c signed bytes to swift unsigned bytes.
    let nameBytes = nameBuffer.map { UInt8(bitPattern: $0) }
    return self.decodeCString(bytes: nameBytes)
  }

  func getInfo(pid: pid_t) throws -> ProcessInfo {
    var taskAllInfo = proc_taskallinfo()
    let expectedByteCount = Int32(MemoryLayout<proc_taskallinfo>.size)
    // proc_pidinfo writes to taskAllInfo and returns bytes it wrote
    let copiedByteCount = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &taskAllInfo, expectedByteCount)

    guard copiedByteCount > 0 else {
      if errno == ESRCH {
        throw ProcessInspectorError.pidNotFound
      }
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    guard copiedByteCount == expectedByteCount else {
      throw ProcessInspectorError.unexpectedSysResult(
        "Expected \(expectedByteCount) bytes. received \(copiedByteCount) bytes")
    }

    var bsdInfo = taskAllInfo.pbsd  // Identity, parent, status, and start time.
    let taskInfo = taskAllInfo.ptinfo  // Memory, CPU time, and threads.

    // C array pbi_name = tuple thjus copy raw bytes into swift array
    let nameBytes = withUnsafeBytes(of: &bsdInfo.pbi_name) {
      buffer in Array(buffer)
    }

    return ProcessInfo(
      pid: pid_t(bsdInfo.pbi_pid),
      parentPID: pid_t(bsdInfo.pbi_ppid),
      name: self.decodeCString(bytes: nameBytes),
      status: bsdInfo.pbi_status,
      startTime: bsdInfo.pbi_start_tvsec,
      memUsage: taskInfo.pti_resident_size,
      virtMemUsage: taskInfo.pti_virtual_size,
      userCPUTime: taskInfo.pti_total_user,
      sysCPUTime: taskInfo.pti_total_system,
      threadCount: taskInfo.pti_threadnum,
      openFileCount: bsdInfo.pbi_nfiles
    )
  }

  func getFileDescriptors(of pid: pid_t) throws -> [proc_fdinfo] {
    // call without a buffer -> returns how many bytes would be written, so we can allocate
    let estRequiredByteCount = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)

    guard estRequiredByteCount > 0 else {
      if errno == ESRCH {
        throw ProcessInspectorError.pidNotFound
      }
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    // stride = size of one  descriptor bytes+padding
    let descriptorStride = MemoryLayout<proc_fdinfo>.stride
    let descriptorCapacity = (Int(estRequiredByteCount) / descriptorStride) + Self.bufferHeadroom

    var descriptorsBuffer = [proc_fdinfo](repeating: proc_fdinfo(), count: descriptorCapacity)

    // calc total buffer size
    let descriptorBufferSizeInBytes = Int32(descriptorsBuffer.count * descriptorStride)

    // write descriptors into buffer (returns total bytes written)
    let copiedByteCount = proc_pidinfo(
      pid, PROC_PIDLISTFDS, 0, &descriptorsBuffer, descriptorBufferSizeInBytes)

    guard copiedByteCount >= 0 else {
      if errno == ESRCH {
        throw ProcessInspectorError.pidNotFound
      }
      throw ProcessInspectorError.sysCallFailed(errno)
    }

    // check total descriptors received and strip trailing bytes
    let copiedDescriptorCount = Int(copiedByteCount) / descriptorStride
    return Array(descriptorsBuffer.prefix(copiedDescriptorCount))
  }

  /// Strips any trailing empty bytes and returns an UTF-8 string
  private func decodeCString(bytes: [UInt8]) -> String {
    let nameBytes = bytes.prefix { $0 != 0 }
    return String(decoding: nameBytes, as: UTF8.self)
  }
}
