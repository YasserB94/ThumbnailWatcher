import Darwin
import Foundation

/// Errors encountered while inspecting processes.
public enum ProcessInspectorError: Error {
  /// The system returned no process identifiers.
  case noPIDsFound
  /// A system call failed with the given POSIX error.
  case sysCallFailed(POSIXErrorCode)
  /// The system returned an unrecognized error number.
  case unknownSysError(Int32)
  /// A system call returned an unexpected result.
  case unexpectedSysResult(String?)
}
/// Inspects running processes and their open files using libproc.
public struct ProcessInspector: Sendable {
  /// The shared process inspector.
  public static let shared = ProcessInspector()

  // Extra headroom in memory buffers created when requesting process info
  // we often need to check howmuch memory we need to allocate, though between allocation and retrieval
  // there could be changes to the info. thus we add some headroom ensuring there is enough space in the buffer
  private static let bufferHeadroom = 128

  /// Returns the process identifiers reported by the system.
  public func listPIDs() throws -> [pid_t] {
    // get amount of running processes so we can allocate enough memory
    let estPidCount = try self.callSys { proc_listallpids(nil, 0) }

    guard estPidCount > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    var pidsBuffer = [pid_t](repeating: 0, count: Int(estPidCount) + Self.bufferHeadroom)

    // C needs the size of allocated pids array -> num slots * slotsize
    let pidsBufferSizeInBytes = Int32(pidsBuffer.count * MemoryLayout<pid_t>.stride)

    // write all pids into buffer -> returns total written PIDS
    let pidCount = try self.callSys { proc_listallpids(&pidsBuffer, pidsBufferSizeInBytes) }

    guard pidCount > 0 else {
      throw ProcessInspectorError.noPIDsFound
    }

    return Array(
      // Drop any trailing space from the buffer
      pidsBuffer.prefix(Int(pidCount))
    )
  }

  /// Returns the name of the specified process.
  public func getName(pid: pid_t) throws -> String {
    // kernel names are <=32bytes ?
    var nameBuffer = [CChar](repeating: 0, count: 64)
    let nameLength = try self.callSys { proc_name(pid, &nameBuffer, UInt32(nameBuffer.count)) }
    guard nameLength > 0 else {
      throw ProcessInspectorError.unexpectedSysResult("Empty process name")
    }

    // convet c signed bytes to swift unsigned bytes.
    let nameBytes = nameBuffer.map { UInt8(bitPattern: $0) }
    return self.decodeCString(bytes: nameBytes)
  }

  /// Returns a snapshot of the process and its resource usage.
  public func getInfo(pid: pid_t) throws -> ProcessInfo {
    var taskAllInfo = proc_taskallinfo()
    let expectedByteCount = Int32(MemoryLayout<proc_taskallinfo>.size)
    // proc_pidinfo writes to taskAllInfo and returns bytes it wrote
    let copiedByteCount = try self.callSys {
      proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &taskAllInfo, expectedByteCount)
    }

    guard copiedByteCount == expectedByteCount else {
      throw ProcessInspectorError.unexpectedSysResult(
        "Expected \(expectedByteCount) bytes. received \(copiedByteCount) bytes")
    }

    // id, parent, status, start
    var bsdInfo = taskAllInfo.pbsd
    // memory,cpu,threads
    let taskInfo = taskAllInfo.ptinfo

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

  /// Returns the process's open file descriptors.
  public func getFileDescriptors(of pid: pid_t) throws -> [proc_fdinfo] {
    // call without a buffer -> returns how many bytes would be written, so we can allocate
    let estRequiredByteCount = try self.callSys { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0) }

    // stride = size of one  descriptor bytes+padding
    let descriptorStride = MemoryLayout<proc_fdinfo>.stride
    let descriptorCapacity = (Int(estRequiredByteCount) / descriptorStride) + Self.bufferHeadroom

    var descriptorsBuffer = [proc_fdinfo](repeating: proc_fdinfo(), count: descriptorCapacity)

    // calc total buffer size
    let descriptorBufferSizeInBytes = Int32(descriptorsBuffer.count * descriptorStride)

    // write descriptors into buffer (returns total bytes written)
    let copiedByteCount = try self.callSys {
      proc_pidinfo(
        pid, PROC_PIDLISTFDS, 0, &descriptorsBuffer, descriptorBufferSizeInBytes)
    }

    // check total descriptors received and strip trailing bytes
    let copiedDescriptorCount = Int(copiedByteCount) / descriptorStride
    return Array(descriptorsBuffer.prefix(copiedDescriptorCount))
  }

  /// Returns the descriptor's filesystem path, or `nil` if it has none.
  public func getFilePath(pid: pid_t, descriptor: proc_fdinfo) throws -> String? {
    /// Only vnode descriptors reference fs
    guard descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else {
      return nil
    }

    var vnodeInfo = vnode_fdinfowithpath()
    let expectedByteCount = Int32(MemoryLayout<vnode_fdinfowithpath>.size)

    let copiedByteCount = try self.callSys {
      proc_pidfdinfo(
        pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO,
        &vnodeInfo,
        expectedByteCount
      )
    }
    guard copiedByteCount == expectedByteCount else {
      throw ProcessInspectorError.unexpectedSysResult(
        "Expected \(expectedByteCount) bytes. received \(copiedByteCount) bytes"
      )
    }

    let pathBytes = withUnsafeBytes(of: &vnodeInfo.pvip.vip_path) { buffer in
      Array(buffer)
    }

    let path = self.decodeCString(bytes: pathBytes)
    return path.isEmpty ? nil : path
  }

  /// Returns paths in descriptor order, skipping descriptors without a path or those with errors
  public func getFilePaths(pid: pid_t, descriptors: [proc_fdinfo]) -> [String] {
    return descriptors.map { try? self.getFilePath(pid: pid, descriptor: $0) }.compactMap { $0 }
  }

  /// Strips any trailing empty bytes and returns an UTF-8 string
  private func decodeCString(bytes: [UInt8]) -> String {
    let nameBytes = bytes.prefix { $0 != 0 }
    return String(decoding: nameBytes, as: UTF8.self)
  }

  /// Clears errno runs call and throws on failure
  ///
  /// - throws ProcessInspectorError
  /// - throws POSIXError
  private func callSys(_ cb: () -> Int32) throws -> Int32 {
    errno = 0
    let result = cb()

    guard result <= 0 else {
      return result
    }
    let errorCode = errno

    // could be 0 on succes - empty
    if result == 0 && errorCode == 0 {
      return result
    }

    guard let posixError = POSIXErrorCode(rawValue: errorCode) else {
      throw ProcessInspectorError.unknownSysError(errorCode)
    }
    throw POSIXError(posixError)

  }

}
