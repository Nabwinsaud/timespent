import Foundation
import Testing
@testable import Timespent

@Test func survivesHalfWrittenLineAndKeepsLastSeen() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let log = try EventLog(directory: directory)
    let sleep = Event(at: Date(timeIntervalSince1970: 1_798_117_708), event: .sleep, steady: 10, battery: 14, charger: false)
    var wake = sleep
    wake.event = .wake

    try log.append(sleep)
    // What a power cut in the middle of a write leaves behind.
    try (Data(contentsOf: log.file) + Data("{\"at\":\"2026".utf8)).write(to: log.file)
    try log.append(wake)
    #expect(try log.read(last: 10) == [sleep, wake])
    #expect(try log.read(last: 1) == [wake])

    #expect(log.readLastSeen() == nil)
    let seen = LastSeen(at: wake.at, boot: "A")
    try log.saveLastSeen(seen)
    #expect(log.readLastSeen() == seen)

    try log.deleteAll()
    #expect(try log.read(last: 10).isEmpty)
    #expect(log.readLastSeen() == nil)
}
