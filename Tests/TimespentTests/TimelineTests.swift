import Foundation
import Testing
@testable import Timespent

private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kathmandu")!
    return calendar
}()
private let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24))!
private let editor = AppID(id: "editor", name: "Editor")
private let browser = AppID(id: "browser", name: "Browser")

/// Minutes after midnight on 24 December.
private func at(_ minutes: Double) -> Date { midnight.addingTimeInterval(minutes * 60) }

private func event(_ minutes: Double, _ kind: Event.Kind, app: AppID? = nil, ago: Double? = nil,
                   clockError: Double = 0) -> Event {
    Event(at: at(minutes + clockError), event: kind, steady: Int(minutes * 60) + 1_000_000,
          ago: ago.map { Int($0 * 60) }, app: app?.id, name: app?.name)
}

private func start(_ minutes: Double, macWasOff: Bool, lastSeen: Double, bootedAt: Double) -> Event {
    var event = event(minutes, .start)
    event.macWasOff = macWasOff
    event.lastSeen = at(lastSeen)
    event.bootedAt = at(bootedAt)
    return event
}

private func check(_ events: [Event], until end: Double, _ expected: [(Double, Double, MacState)],
                   _ location: SourceLocation = #_sourceLocation) {
    let result = History(events, until: at(end)).segments
    #expect(result == expected.map { Segment(start: at($0.0), end: at($0.1), state: $0.2) }, sourceLocation: location)
}

@Test func sleepIgnoresBackgroundWakes() {
    check([event(0, .start), event(0, .app, app: editor), event(60, .sleep),
           event(80, .app, app: browser), event(81, .away), event(120, .wake), event(120, .app, app: editor)],
          until: 130, [(0, 60, .active(editor)), (60, 120, .asleep), (120, 130, .active(editor))])
}

@Test func awayStartsAtTheLastInput() {
    check([event(0, .start), event(0, .app, app: editor), event(9, .app, app: browser), event(13, .away, ago: 5)],
          until: 20, [(0, 8, .active(editor)), (8, 20, .away)])
}

@Test func awayNeverReachesBackIntoSleep() {
    check([event(0, .start), event(0, .app, app: editor), event(10, .sleep), event(20, .wake), event(21, .away, ago: 8)],
          until: 30, [(0, 10, .active(editor)), (10, 20, .asleep), (20, 30, .away)])
}

@Test func lateNoticedSleepIsMovedBack() {
    check([event(0, .start), event(0, .app, app: editor), event(60, .sleep, ago: 30), event(60, .wake), event(60, .app, app: editor)],
          until: 70, [(0, 30, .active(editor)), (30, 60, .asleep), (60, 70, .active(editor))])
}

@Test func shutdownIsOffUntilBoot() {
    check([event(0, .start), event(0, .app, app: editor), event(60, .powerOff), event(60.5, .quit),
           start(125, macWasOff: true, lastSeen: 59, bootedAt: 124)],
          until: 130, [(0, 60.5, .active(editor)), (60.5, 124, .off), (124, 125, .untracked), (125, 130, .away)])
}

@Test func cancelledShutdownKeepsCounting() {
    check([event(0, .start), event(0, .app, app: editor), event(60, .powerOff), event(70, .app, app: browser)],
          until: 80, [(0, 70, .active(editor)), (70, 80, .active(browser))])
}

@Test func crashIsOffFromTheLastSignOfLife() {
    check([event(0, .start), event(0, .app, app: editor), start(125, macWasOff: true, lastSeen: 90, bootedAt: 124)],
          until: 125, [(0, 90, .active(editor)), (90, 124, .off), (124, 125, .untracked)])
}

@Test func batteryDiesDuringSleep() {
    check([event(0, .start), event(0, .app, app: editor), event(10, .sleep), start(500, macWasOff: true, lastSeen: 300, bootedAt: 499)],
          until: 500, [(0, 10, .active(editor)), (10, 300, .asleep), (300, 499, .off), (499, 500, .untracked)])
}

@Test func quittingTheAppIsNotOff() {
    let quit = [event(0, .start), event(0, .app, app: editor), event(10, .quit)]
    check(quit + [start(60, macWasOff: false, lastSeen: 9, bootedAt: -900)], until: 70,
          [(0, 10, .active(editor)), (10, 60, .untracked), (60, 70, .away)])
    check(quit + [start(60, macWasOff: true, lastSeen: 9, bootedAt: 58)], until: 70,
          [(0, 10, .active(editor)), (10, 60, .untracked), (60, 70, .away)])
}

@Test func logOutIsNotOff() {
    check([event(0, .start), event(0, .app, app: editor), event(10, .powerOff), event(10, .quit),
           start(60, macWasOff: false, lastSeen: 9, bootedAt: -900)],
          until: 70, [(0, 10, .active(editor)), (10, 60, .untracked), (60, 70, .away)])
}

@Test func clockChangeKeepsRealDurations() {
    // The clock was three hours behind until minute 60.
    check([event(0, .start, clockError: -180), event(0, .app, app: editor, clockError: -180),
           event(60, .clockChanged), event(90, .app, app: browser)],
          until: 100, [(0, 90, .active(editor)), (90, 100, .active(browser))])
}

@Test func sleepAcrossMidnightIsSplitAndDaysAddUp() {
    let history = History([event(-120, .start), event(-120, .app, app: editor), event(-60, .sleep),
                           event(420, .wake), event(420, .app, app: browser), event(480, .app, app: editor)],
                          until: at(600))
    let today = Day(containing: at(1), history: history, now: at(600), calendar: calendar)
    let yesterday = Day(containing: at(-1), history: history, now: at(600), calendar: calendar)

    #expect(yesterday.asleep == 60 * 60 && today.asleep == 420 * 60)
    #expect(yesterday.segments.reduce(0) { $0 + $1.duration } == 24 * 3600)
    #expect(today.segments.reduce(0) { $0 + $1.duration } == 600 * 60)
    let hour: TimeInterval = 3600
    let expected: [Day.AppUse] = [Day.AppUse(app: editor, time: 2 * hour), Day.AppUse(app: browser, time: hour)]
    #expect(today.apps == expected)
    #expect(today.longestStretch == Segment(start: at(420), end: at(600), state: .active(browser)))
    #expect(today.active == 180 * 60 && today.awake == 180 * 60)
}

@Test func batteryUsedLeavesOutCharging() {
    func power(_ minutes: Double, _ percent: Int, _ charger: Bool) -> Event {
        var event = event(minutes, .battery)
        (event.battery, event.charger) = (percent, charger)
        return event
    }
    let history = History([power(1, 50, false), power(2, 40, false), power(3, 40, true), power(4, 60, true),
                           power(5, 60, false), power(6, 57, false)], until: at(10))
    #expect(Day(containing: at(1), history: history, now: at(10), calendar: calendar).batteryUsed == 13)
}

@Test func awayAfterFiveMinutesUnlessVideoPlays() {
    var attention = Attention(now: 0)
    attention.update(now: 299, idle: 299, videoPlaying: false, hidden: false)
    #expect(!attention.isAway)
    attention.update(now: 300, idle: 300, videoPlaying: false, hidden: false)
    #expect(attention.isAway && attention.lastActive == 0)
    attention.update(now: 310, idle: 310, videoPlaying: true, hidden: false)
    #expect(attention.isAway)
    attention.update(now: 320, idle: 1, videoPlaying: false, hidden: false)
    #expect(!attention.isAway)

    // Forty minutes of video, then five quiet minutes: away starts when the video stopped.
    attention.update(now: 2720, idle: 2400, videoPlaying: true, hidden: false)
    #expect(!attention.isAway)
    attention.update(now: 3020, idle: 2700, videoPlaying: false, hidden: false)
    #expect(attention.isAway && attention.lastActive == 2720)
}

@Test func lockingIsAwayAtOnceAndUnlockingComesBack() {
    var attention = Attention(now: 0)
    attention.update(now: 60, idle: 2, videoPlaying: false, hidden: true)
    #expect(attention.isAway && attention.lastActive == 58)
    attention.update(now: 90, idle: 0, videoPlaying: false, hidden: true)
    #expect(attention.isAway)
    attention.update(now: 95, idle: 5, videoPlaying: false, hidden: false)
    #expect(!attention.isAway)
}

@Test(arguments: [(3, 8, 23.0), (11, 1, 25.0), (12, 24, 24.0)])
func hourLabelsFollowTheClockWhenItChanges(month: Int, day: Int, hours: Double) {
    var losAngeles = Calendar(identifier: .gregorian)
    losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let noon = losAngeles.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    let result = Day(containing: noon, history: History([], until: noon), now: noon, calendar: losAngeles)
    #expect(result.interval.duration == hours * 3600)
    #expect(result.clockMarks.map { losAngeles.component(.hour, from: $0) } == [0, 6, 12, 18, 0])
    #expect(result.clockMarks.allSatisfy { losAngeles.component(.minute, from: $0) == 0 })
}
