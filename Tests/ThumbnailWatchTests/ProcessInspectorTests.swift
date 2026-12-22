import Darwin
import Foundation
import Testing

@testable import ThumbnailWatch

/// Run a serialized suite so tests are not in parallel since we want fresh reads from the system
@Suite(.serialized)
struct ProcessInspectorTests {

  @Test func listPIDs() throws {
    let pid = getpid()
    let pids = try ProcessInspector.shared.listPIDs()

    #expect(!pids.isEmpty)
    #expect(pids.contains(pid))
  }

  @Test func getName() throws {
    let pid = getpid()
    let name = try ProcessInspector.shared.getName(pid: pid)
    #expect(!name.isEmpty)
  }

  @Test func getInfo() throws {
    let pid = getpid()
    let parentPID = getppid()
    let info = try ProcessInspector.shared.getInfo(pid: pid)

    #expect(info.pid == pid)
    #expect(info.id == pid)
    #expect(info.parentPID == parentPID)
    #expect(!info.name.isEmpty)
    #expect(info.startTime > 0)
    #expect(info.memUsage > 0)
    #expect(info.virtMemUsage > 0)
    #expect(info.threadCount > 0)
  }

  @Test func getFileDescriptors() throws {
    let pid = getpid()
    let descriptors = try ProcessInspector.shared.getFileDescriptors(of: pid)
    #expect(!descriptors.isEmpty)
  }

  @Test func getFilePath() throws {
    let pid = getpid()

    /// open known file
    let fd = open("/dev/null", O_RDONLY)
    try #require(fd >= 0)
    defer { close(fd) }

    let descriptors = try ProcessInspector.shared.getFileDescriptors(of: pid)
    let descriptor = try #require(
      descriptors.first { $0.proc_fd == fd }
    )

    let path = try ProcessInspector.shared.getFilePath(
      pid: pid,
      descriptor: descriptor
    )

    #expect(path == "/dev/null")
  }

  @Test func getFilePaths() throws {
    let pid = getpid()
    /// open known file
    let fd = open("/dev/null", O_RDONLY)
    try #require(fd >= 0)
    defer { close(fd) }
    let paths = try ProcessInspector.shared.getFilePaths(
      pid: pid,
      descriptors: try ProcessInspector.shared.getFileDescriptors(of: pid)
    )

    #expect(paths.count == 1)
    #expect(paths.first != nil)
    #expect(paths.first! == "/dev/null")

  }
}
