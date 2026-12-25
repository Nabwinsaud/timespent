import Foundation

struct AppID: Hashable {
    var id: String
    var name: String
}

enum MacState: Hashable {
    case active(AppID), away, asleep, off
    /// In use according to macOS, before Timespent was installed. The app is not known.
    case screenOn
    /// The Mac was on, but Timespent was not running.
    case untracked
}

struct Segment: Equatable {
    var start: Date
    var end: Date
    var state: MacState
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct BatteryPoint: Equatable {
    var date: Date
    var percent: Int
    var charger: Bool
}

/// Turns raw events into a time line without gaps or overlaps. The rules are explained in PLAN.md.
struct History {
    private(set) var segments: [Segment] = []
    private(set) var battery: [BatteryPoint] = []

    init(_ events: [Event], until now: Date) {
        guard !events.isEmpty else { return }
        let dates = Self.correctedDates(events)
        var state = MacState.untracked
        var since = dates[0]
        /// `ago` never reaches back past the last start, sleep or wake.
        var floor = dates[0]
        var powerOffAt: Date?

        func change(to new: MacState, at date: Date) {
            guard new != state else { return }
            let date = max(date, floor)
            if since < date { segments.append(Segment(start: since, end: date, state: state)) }
            while let last = segments.last, last.end > date {
                segments.removeLast()
                if last.start < date { segments.append(Segment(start: last.start, end: date, state: last.state)) }
            }
            state = new
            since = date
        }

        for (index, event) in events.enumerated() {
            let date = dates[index]
            let began = date.addingTimeInterval(-Double(event.ago ?? 0))
            // macOS logs no battery level with screen changes; imported ones only repeat an older level.
            let isStale = event.imported == true && (event.event == .screenOn || event.event == .screenOff)
            if !isStale, let percent = event.battery, let charger = event.charger {
                battery.append(BatteryPoint(date: date, percent: percent, charger: charger))
            }

            switch event.event {
            case .start:
                // Imported history runs right up to the first start, so there is no gap to explain.
                if index > 0, event.imported == true || events[index - 1].imported != true {
                    let before = dates[index - 1]
                    let alive = min(max(event.lastSeen ?? before, before), date)
                    floor = min(floor, alive)
                    if event.macWasOff == true {
                        if state != .untracked { change(to: .off, at: alive) }
                        change(to: .untracked, at: min(max(event.bootedAt ?? date, alive), date))
                    } else if state == .off {
                        state = .untracked // It was a log out, not a shutdown.
                    } else {
                        change(to: .untracked, at: alive)
                    }
                }
                change(to: .away, at: date)
                floor = date
            case .quit:
                // macOS announces a shutdown first, then closes the apps.
                let shuttingDown = powerOffAt.map { date.timeIntervalSince($0) < 120 } ?? false
                change(to: shuttingDown ? .off : .untracked, at: date)
            case .powerOff:
                powerOffAt = date
            case .sleep:
                change(to: .asleep, at: began)
                floor = date
            case .wake:
                if state == .asleep { change(to: event.imported == true ? .screenOn : .away, at: date) }
                floor = date
            case .app:
                // Between sleep and wake this can only be a background wake.
                guard state != .asleep, let id = event.app else { break }
                change(to: .active(AppID(id: id, name: event.name ?? id)), at: date)
            case .away:
                if state != .asleep { change(to: .away, at: began) }
            case .screenOn where event.imported == true && state != .asleep:
                change(to: .screenOn, at: date)
            case .screenOff where event.imported == true && state != .asleep:
                change(to: .away, at: date)
            case .battery, .screenOff, .screenOn, .clockChanged, .timeZoneChanged:
                break
            }
        }
        if since < now { segments.append(Segment(start: since, end: now, state: state)) }
    }

    /// When the clock jumped, trust the newest clock and move earlier events of the same boot to match.
    /// Small differences are normal drift over a long uptime and stay as they are.
    private static func correctedDates(_ events: [Event]) -> [Date] {
        var dates = events.map(\.at)
        var correction = 0.0
        for index in events.indices.dropLast().reversed() {
            let next = events[index + 1]
            if next.event == .start && next.macWasOff != false {
                correction = 0
            } else {
                let jump = next.at.timeIntervalSince(events[index].at) - Double(next.steady - events[index].steady)
                if abs(jump) > 60 { correction += jump }
            }
            dates[index] = events[index].at.addingTimeInterval(correction)
        }
        return dates
    }
}

/// One calendar day, cut out of the history.
struct Day {
    struct AppUse: Equatable {
        var app: AppID
        var time: TimeInterval
    }

    let interval: DateInterval
    /// Midnight, 6, 12, 18 and midnight on the clock. Not equal quarters on a day when the clocks change.
    let clockMarks: [Date]
    let segments: [Segment]
    let battery: [BatteryPoint]
    let apps: [AppUse]
    /// Longest time in use without going away or to sleep.
    let longestStretch: Segment?
    let longestSleep: Segment?
    /// Percent lost while not on the charger.
    let batteryUsed: Int

    init(containing date: Date, history: History, now: Date, calendar: Calendar = .autoupdatingCurrent) {
        let interval = calendar.dateInterval(of: .day, for: date)!
        let end = min(interval.end, now)
        var segments = history.segments.compactMap { segment -> Segment? in
            let start = max(segment.start, interval.start), stop = min(segment.end, end)
            return start < stop ? Segment(start: start, end: stop, state: segment.state) : nil
        }
        let recordedFrom = segments.first?.start ?? end
        if interval.start < recordedFrom {
            segments.insert(Segment(start: interval.start, end: recordedFrom, state: .untracked), at: 0)
        }
        self.interval = interval
        clockMarks = [interval.start] + [6, 12, 18].compactMap {
            calendar.date(bySettingHour: $0, minute: 0, second: 0, of: interval.start)
        } + [interval.end]
        self.segments = segments

        var use: [String: AppUse] = [:]
        for segment in segments {
            guard case .active(let app) = segment.state else { continue }
            use[app.id, default: AppUse(app: app, time: 0)].time += segment.duration
        }
        apps = use.values.sorted { ($0.time, $1.app.id) > ($1.time, $0.app.id) }

        let blocks = Self.blocks(segments)
        longestStretch = blocks.filter { $0.state.isActive }.max { $0.duration < $1.duration }
        longestSleep = blocks.filter { $0.state == .asleep }.max { $0.duration < $1.duration }

        battery = history.battery.filter { $0.date >= interval.start && $0.date <= end }
        batteryUsed = zip(battery, battery.dropFirst()).reduce(0) { sum, pair in
            pair.0.charger || pair.1.charger ? sum : sum + max(0, pair.0.percent - pair.1.percent)
        }
    }

    var active: TimeInterval { total { $0.isActive } }
    var away: TimeInterval { total { $0 == .away } }
    var asleep: TimeInterval { total { $0 == .asleep } }
    var off: TimeInterval { total { $0 == .off } }
    var untracked: TimeInterval { total { $0 == .untracked } }
    var awake: TimeInterval { active + away }
    var isEmpty: Bool { segments.allSatisfy { $0.state == .untracked } }

    /// Segments with all apps in a row joined into one, for drawing.
    var blocks: [Segment] { Self.blocks(segments) }

    private func total(_ matches: (MacState) -> Bool) -> TimeInterval {
        segments.reduce(0) { matches($1.state) ? $0 + $1.duration : $0 }
    }

    private static func blocks(_ segments: [Segment]) -> [Segment] {
        segments.reduce(into: []) { blocks, segment in
            if let last = blocks.last, last.state == segment.state || (last.state.isActive && segment.state.isActive) {
                blocks[blocks.count - 1].end = segment.end
            } else {
                blocks.append(segment)
            }
        }
    }
}

extension MacState {
    var isActive: Bool {
        switch self {
        case .active, .screenOn: true
        case .away, .asleep, .off, .untracked: false
        }
    }
}

func durationText(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60)
    if minutes == 0 { return seconds > 0 ? "<1m" : "0m" }
    return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
}
