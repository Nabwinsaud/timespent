import Foundation
import Testing
@testable import Timespent

private func time(_ text: String) -> Date { try! Date("2026-12-23T\(text)+05:45", strategy: .iso8601) }

@Test func readsTheMacOSPowerLog() {
    let log = """
    PM ASL data store: /var/log/powermanagement
    2026-12-23 09:01:18 +0545 Notification        \tDisplay is turned off   \t
    2026-12-23 09:01:23 +0545 Sleep               \tEntering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:59%) 950 secs
    2026-12-23 09:17:13 +0545 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to rtc/SleepService Using BATT (Charge:58%) 2 secs
    2026-12-23 09:17:15 +0545 Sleep               \tEntering Sleep state due to 'Sleep Service Back to Sleep' Using Batt (Charge:58%) 1039 secs
    2026-12-23 09:17:16 +0545 Wake Requests       \t[*process=dasd request=SleepService deltaSecs=926]
    2026-12-23 19:42:15 +0545 Notification        \tDisplay is turned on    \t
    2026-12-23 19:42:15 +0545 Wake                \tWake from Deep Idle [CDNVA] : due to lid Using AC (Charge:55%)
    2026-12-23 20:00:00 +0545 Assertions          \tPID 1(x) Created
    2026-12-23 21:00:00 +0545 Start               \tpowerd process is started
    2026-12-23 22:00:00 +0545 Notification        \tDisplay is turned off   \t
    2026-12-23 23:00:00 +0545 Notification        \tDisplay is turned on    \t
    """
    let (imported, skipped) = SystemHistory.parse(log, before: time("22:30:00"))
    #expect(skipped == 0)
    var start = Event(at: time("22:30:00"), event: .start, steady: 100)
    start.bootedAt = time("21:00:00")
    let app = Event(at: time("22:30:00"), event: .app, steady: 100, app: "editor", name: "Editor")
    let history = History(imported + [start, app], until: time("22:40:00"))

    #expect(history.segments == [
        Segment(start: time("09:01:18"), end: time("09:01:23"), state: .away),
        Segment(start: time("09:01:23"), end: time("19:42:15"), state: .asleep),
        Segment(start: time("19:42:15"), end: time("20:00:00"), state: .screenOn),
        Segment(start: time("20:00:00"), end: time("21:00:00"), state: .off),
        Segment(start: time("21:00:00"), end: time("22:00:00"), state: .screenOn),
        Segment(start: time("22:00:00"), end: time("22:30:00"), state: .away),
        Segment(start: time("22:30:00"), end: time("22:40:00"), state: .active(AppID(id: "editor", name: "Editor"))),
    ])
    #expect(history.battery.map(\.percent).prefix(3) == [59, 58, 55])
    #expect(history.battery[2].charger)
}

@Test func countsPowerLogLinesInAnUnknownFormat() {
    let log = """
    2026-12-23 09:01:23 +0545 Sleep               \tGoing to sleep
    2026-12-23T09:01:24 +0545 Sleep               \tEntering Sleep state Using Batt (Charge:59%)
    2026-12-23 09:17:13 +0545 Wake                \tWake from Deep Idle Using BATT (Charge=58)
    2026-12-23 09:17:14 +0545 Assertions          \tNot ours to read
    """
    #expect(SystemHistory.parse(log, before: time("22:30:00")).skipped == 3)
}
