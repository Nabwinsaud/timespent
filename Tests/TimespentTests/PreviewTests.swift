import SwiftUI
import Testing
@testable import Timespent

/// Draws the main screen with made-up data: PREVIEW_DIR=/some/folder ./test.sh --filter preview
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["PREVIEW_DIR"] != nil))
func preview() throws {
    let directory = URL(filePath: ProcessInfo.processInfo.environment["PREVIEW_DIR"]!)
    let midnight = Calendar.current.startOfDay(for: .now)
    var events: [Event] = []
    func add(_ hour: Double, _ kind: Event.Kind, _ battery: Int, _ app: (String, String)? = nil, charger: Bool = false) {
        events.append(Event(at: midnight.addingTimeInterval(hour * 3600), event: kind, steady: Int(hour * 3600) + 1_000_000,
                            battery: battery, charger: charger, app: app?.0, name: app?.1))
    }
    let xcode = ("com.apple.Terminal", "Terminal"), safari = ("com.apple.Safari", "Safari")
    let notes = ("com.apple.Notes", "Notes"), music = ("com.apple.Music", "Music")
    let mail = ("com.apple.mail", "Mail"), calendar = ("com.apple.iCal", "Calendar")
    for (daysAgo, hours) in [(6, 5.0), (5, 7.5), (4, 9.0), (3, 6.5), (2, 10.0), (1, 8.0)] {
        let start = Double(-24 * daysAgo) + 8
        add(start, .start, 95); add(start, .app, 95, safari); add(start + hours, .away, 40); add(start + hours + 1, .sleep, 38)
    }
    add(-3, .wake, 80); add(-3, .app, 80, safari); add(-0.4, .sleep, 71)
    add(7.2, .wake, 66); add(7.2, .app, 66, mail); add(7.8, .app, 62, calendar); add(8.1, .app, 60, xcode)
    add(9.9, .app, 45, safari); add(10.4, .away, 41); add(10.9, .app, 38, xcode); add(12.6, .sleep, 24)
    add(13.5, .wake, 23); add(13.5, .app, 23, notes); add(13.6, .battery, 22, charger: true); add(14.3, .app, 60, xcode, charger: true)
    add(15.4, .app, 100, music, charger: true); add(15.7, .away, 100); add(16.0, .app, 97, safari); add(17.2, .app, 86, xcode)
    add(18.3, .powerOff, 78); add(18.301, .quit, 78)
    var restart = events[events.count - 1]
    restart.event = .start
    restart.at = midnight.addingTimeInterval(19.5 * 3600)
    (restart.macWasOff, restart.steady, restart.battery, restart.bootedAt) = (true, 60, 77, restart.at)
    events.append(restart)
    events.append(Event(at: restart.at, event: .app, steady: 60, battery: 77, charger: false, app: safari.0, name: safari.1))
    let now = midnight.addingTimeInterval(20.6 * 3600)
    events.append(Event(at: now, event: .battery, steady: 4020, battery: 69, charger: false))

    for (name, history) in [("day", History(events, until: now)), ("empty", History([], until: now))] {
        for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let view = NSHostingView(rootView: ContentView(history: history, now: now, problem: nil, deleteHistory: {})
                .background(Color(nsColor: .windowBackgroundColor)))
            let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: appearance)
            window.contentView = view
            window.setContentSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.3)
            let size = view.bounds.size
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = size
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appending(path: "\(name)-\(mode).png"))
        }
    }
}
