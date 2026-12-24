import Foundation

/// The week of sleep, wake, screen and battery history that macOS already keeps, so a new install is not empty.
/// The format of `pmset -g log` is undocumented: lines that look different are skipped.
enum SystemHistory {
    static func read(before end: Date) -> [Event] {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/pmset")
        process.arguments = ["-g", "log"]
        let output = Pipe()
        process.standardOutput = output
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self), before: end)
    }

    static func parse(_ text: String, before end: Date) -> [Event] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"

        var events: [Event] = []
        var asleep = false
        var power = Power()
        var lastLine: Substring?

        for line in text.split(separator: "\n") {
            // "2026-12-24 18:59:32 +0545 Wake                \tWake from Deep Idle ..."
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, parts[0].count > 26, parts[0].hasPrefix("20") else { continue }
            defer { lastLine = parts[0] }
            let kind = parts[0].dropFirst(26).trimmingCharacters(in: .whitespaces)
            guard ["Sleep", "Wake", "DarkWake", "Notification", "Start"].contains(kind),
                  let date = formatter.date(from: String(parts[0].prefix(25))) else { continue }
            guard date < end else { break }
            let message = parts[1]

            func add(_ kind: Event.Kind) {
                events.append(Event(at: date, event: kind, steady: Int(date.timeIntervalSince1970),
                                    battery: power.percent, charger: power.charger, imported: true))
            }

            let before = power
            if let match = message.firstMatch(of: #/Using (AC|BATT).*?\(Charge: ?(\d+)%?\)/#.ignoresCase()) {
                power = Power(percent: Int(match.2), charger: match.1.uppercased() == "AC")
            }
            switch kind {
            case "Sleep" where !asleep && message.hasPrefix("Entering"):
                asleep = true
                add(.sleep)
            case "Wake" where asleep:
                asleep = false
                add(.wake)
            case "Notification" where message.contains("Display is turned on"):
                add(.screenOn)
            case "Notification" where message.contains("Display is turned off"):
                add(.screenOff)
            case "Start":
                // The Mac booted. It went off some time after the line before this one.
                asleep = false
                add(.start)
                events[events.count - 1].macWasOff = true
                events[events.count - 1].bootedAt = date
                events[events.count - 1].lastSeen = lastLine.flatMap { formatter.date(from: String($0.prefix(25))) }
                add(.screenOn)
            default:
                if power != before { add(.battery) }
            }
        }
        return events
    }
}
