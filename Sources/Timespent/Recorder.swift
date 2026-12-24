import AppKit
import IOKit.ps
import IOKit.pwr_mgt

@MainActor
final class Recorder: ObservableObject {
    @Published private(set) var history = History([], until: .now)
    @Published private(set) var now = Date.now
    @Published private(set) var problem: String?

    private var log: EventLog?
    private var events: [Event] = []
    private let boot = systemString("kern.bootsessionuuid")
    private var power = Power.current()
    private var activity: NSObjectProtocol?

    private var attention = Attention(now: steadySeconds())
    /// What the log currently says: an app, or nil for away or not known yet.
    private var loggedApp: String?
    private var loggedAway = false
    private var asleepSince: Double?
    private var lastSleepTotal = sleepTotal()
    private var lastStillHere = 0.0

    func start() {
        do {
            let log = try EventLog(directory: .applicationSupportDirectory.appending(path: "Timespent"))
            events = try log.read(last: Self.keep)
            self.log = log
        } catch {
            problem = error.localizedDescription
        }
        recordStart(previous: log?.readLastSeen())
        importSystemHistory()

        // App Nap would delay the timer. This still lets the Mac sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Recording sleep and wake")
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification) { $0.willSleep() }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.didWake() }
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { $0.sample() }
        observe(workspace, NSWorkspace.willPowerOffNotification) { $0.record(.powerOff) }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.record(.screenOff) }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.record(.screenOn) }
        observe(.default, .NSSystemClockDidChange) { $0.record(.clockChanged) }
        observe(.default, .NSSystemTimeZoneDidChange) { $0.record(.timeZoneChanged) }
        observe(.default, NSApplication.willTerminateNotification) { $0.record(.quit) }
        observeBattery()
    }

    func deleteHistory() {
        write { try $0.deleteAll() }
        guard problem == nil else { return }
        events = []
        recordStart(previous: nil)
    }

    func refresh() {
        now = .now
        history = History(events, until: now)
    }

    private func importSystemHistory() {
        guard let log, log.needsImport, let first = events.first?.at else { return }
        Task {
            let imported = await Task.detached { SystemHistory.read(before: first) }.value
            guard log.needsImport else { return } // History was deleted in the meantime.
            write { try $0.saveImport(imported) }
            events = imported + events
            refresh()
        }
    }

    // MARK: What macOS tells us

    private func recordStart(previous: LastSeen?) {
        record(.start) {
            $0.macWasOff = previous.map { $0.boot != self.boot }
            $0.lastSeen = previous?.at
            $0.bootedAt = bootTime()
        }
        stillHere()
        resetAttention()
        sample()
    }

    private func willSleep() {
        noticeMissedSleep()
        guard asleepSince == nil else { return }
        sample()
        record(.sleep)
        stillHere()
        asleepSince = steadySeconds()
    }

    private func didWake() {
        noticeMissedSleep()
        guard asleepSince != nil else { return }
        wake()
    }

    private func wake() {
        asleepSince = nil
        lastSleepTotal = sleepTotal()
        record(.wake)
        resetAttention()
        sample()
    }

    private func tick() {
        noticeMissedSleep()
        if steadySeconds() - lastStillHere >= 60 {
            stillHere()
            refresh()
        }
        // Sleep can be announced and then not happen. Somebody typing with the screen on proves the Mac is awake.
        if let since = asleepSince, steadySeconds() - since > 60, !screenIsOff(), idleSeconds() < 5 { wake() }
        sample()
    }

    /// The Mac slept although `sleep` was never announced to us.
    private func noticeMissedSleep() {
        let total = sleepTotal()
        let slept = total - lastSleepTotal
        lastSleepTotal = total
        guard asleepSince == nil, slept > 60 else { return }
        record(.sleep) { $0.ago = Int(slept) }
        wake()
    }

    private func resetAttention() {
        attention = Attention(now: steadySeconds())
        loggedApp = nil
        loggedAway = false
    }

    private func sample() {
        guard asleepSince == nil else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let now = steadySeconds()
        attention.update(now: now, idle: idleSeconds(), videoPlaying: videoIsPlaying(),
                         hidden: screenIsOff() || sessionIsHidden() || front?.bundleIdentifier == "com.apple.loginwindow")

        if attention.isAway {
            guard !loggedAway else { return }
            loggedAway = true
            loggedApp = nil
            record(.away) { $0.ago = Int(now - self.attention.lastActive) }
        } else if let front, let id = front.bundleIdentifier ?? front.localizedName {
            // Looking at Timespent does not count as using it, unless nothing else was in front yet.
            guard id != loggedApp, front != .current || loggedApp == nil else { return }
            loggedAway = false
            loggedApp = id
            record(.app) {
                $0.app = id
                $0.name = front.localizedName
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (Recorder) -> Void) {
        // queue nil runs this before macOS continues, so `sleep` is on disk before the Mac sleeps.
        center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { if let self { action(self) } }
            } else {
                Task { @MainActor in if let self { action(self) } }
            }
        }
    }

    private func observeBattery() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let recorder = Unmanaged<Recorder>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { recorder.batteryChanged() }
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func batteryChanged() {
        // macOS also calls this for time-remaining changes, which are not recorded.
        if Power.current() != power { record(.battery) }
    }

    // MARK: Writing

    /// shortcut: only the newest events are kept in memory, about two weeks; the week view and older days need more.
    private static let keep = 20_000

    private func record(_ kind: Event.Kind, _ fill: (inout Event) -> Void = { _ in }) {
        power = Power.current()
        var event = Event(at: .now, event: kind, steady: Int(steadySeconds()),
                          battery: power.percent, charger: power.charger)
        fill(&event)
        write { try $0.append(event) }
        events.append(event)
        if events.count > Self.keep * 2 { events.removeFirst(Self.keep) }
        refresh()
    }

    private func stillHere() {
        lastStillHere = steadySeconds()
        write { try $0.saveLastSeen(LastSeen(at: .now, boot: boot)) }
    }

    private func write(_ action: (EventLog) throws -> Void) {
        guard let log else { return }
        do {
            try action(log)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

struct Power: Equatable {
    var percent: Int?
    var charger: Bool?

    static func current() -> Power {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return Power() }
        for source in sources {
            guard let battery = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  battery[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            return Power(percent: battery[kIOPSCurrentCapacityKey] as? Int,
                         charger: battery[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return Power()
    }
}

private func idleSeconds() -> Double {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

private func screenIsOff() -> Bool { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }

/// Locked, or another user is in front.
private func sessionIsHidden() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return session["CGSSessionScreenIsLocked"] as? Bool == true || session[kCGSessionOnConsoleKey] as? Bool == false
}

/// Video players ask macOS to keep the screen on. Tools like `caffeinate -d` look the same.
private func videoIsPlaying() -> Bool {
    var status: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
          let levels = status?.takeRetainedValue() as? [String: Int] else { return false }
    return levels[kIOPMAssertionTypePreventUserIdleDisplaySleep] ?? 0 > 0
}

private func steadySeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

/// How long this Mac has slept since boot, background wakes left out.
private func sleepTotal() -> Double { steadySeconds() - Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

private func bootTime() -> Date {
    var time = timeval()
    var size = MemoryLayout<timeval>.size
    sysctlbyname("kern.boottime", &time, &size, nil, 0)
    return Date(timeIntervalSince1970: Double(time.tv_sec))
}

private func systemString(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    guard size > 0 else { return "" }
    var bytes = [CChar](repeating: 0, count: size)
    sysctlbyname(name, &bytes, &size, nil, 0)
    return String(cString: bytes)
}
