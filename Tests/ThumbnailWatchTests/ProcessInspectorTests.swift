import Darwin
import Testing

@testable import ThumbnailWatch

@Test func listPIDs() async throws {
  let pid = getpid()
  let pids = try ProcessInspector.shared.listPIDs()

  #expect(!pids.isEmpty)
  #expect(pids.contains(pid))
}

@Test func getName() async throws {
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
