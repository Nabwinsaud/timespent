import Foundation

struct Event: Codable, Equatable {
    enum Kind: String, Codable {
        case start, quit, sleep, wake, powerOff, app, away, battery, screenOff, screenOn, clockChanged, timeZoneChanged
    }

    var at: Date
    var event: Kind
    /// Seconds from a counter that runs during sleep and ignores clock changes. Resets at boot.
    var steady: Int
    var battery: Int?
    var charger: Bool?

    /// The change really happened this many seconds before `at`. On `away`, and on a `sleep` noticed late.
    var ago: Int?

    // Only on `app`.
    var app: String?
    var name: String?

    // Only on `start`.
    var macWasOff: Bool?
    var lastSeen: Date?
    var bootedAt: Date?

    /// From the history macOS keeps, not recorded by Timespent.
    var imported: Bool?
}

struct LastSeen: Codable, Equatable {
    var at: Date
    var boot: String
}

struct EventLog {
    let directory: URL
    var file: URL { directory.appending(path: "events.jsonl") }
    /// Exists once the import has run, even when it found nothing.
    private var importFile: URL { directory.appending(path: "macos-history.jsonl") }
    private var lastSeenFile: URL { directory.appending(path: "last-seen.json") }

    init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func append(_ event: Event) throws {
        var line = try Self.line(event)

        if !FileManager.default.fileExists(atPath: file.path) {
            try Data().write(to: file)
        }
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        if end > 0 {
            // Power loss can leave half a line; keep it from swallowing this event.
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data("\n".utf8) { line = Data("\n".utf8) + line }
        }
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }

    /// The newest events. Damaged lines are skipped.
    func read(last count: Int) throws -> [Event] {
        try [importFile, file].filter { FileManager.default.fileExists(atPath: $0.path) }
            .flatMap { try Data(contentsOf: $0).split(separator: UInt8(ascii: "\n")) }
            .suffix(count)
            .compactMap { try? Self.decoder.decode(Event.self, from: $0) }
    }

    var needsImport: Bool { !FileManager.default.fileExists(atPath: importFile.path) }

    func saveImport(_ events: [Event]) throws {
        try events.map(Self.line).reduce(Data(), +).write(to: importFile, options: .atomic)
    }

    private static func line(_ event: Event) throws -> Data { try encoder.encode(event) + Data("\n".utf8) }

    func saveLastSeen(_ lastSeen: LastSeen) throws {
        try Self.encoder.encode(lastSeen).write(to: lastSeenFile, options: .atomic)
    }

    func readLastSeen() -> LastSeen? {
        guard let data = try? Data(contentsOf: lastSeenFile) else { return nil }
        return try? Self.decoder.decode(LastSeen.self, from: data)
    }

    func deleteAll() throws {
        for url in [file, lastSeenFile] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try saveImport([]) // Deleted means deleted: do not import it again.
    }

    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Local time with its offset, so the file can be compared with a clock by eye.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601DateFormatter.string(
                from: date, timeZone: .autoupdatingCurrent, formatOptions: .withInternetDateTime))
        }
        return encoder
    }()

    private static let decoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
