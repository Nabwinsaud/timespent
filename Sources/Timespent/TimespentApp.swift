import Combine
import ServiceManagement
import SwiftUI

@main
@MainActor
final class TimespentApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let delegate = TimespentApp()

    private let recorder = Recorder()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var updates: AnyCancellable?
    private var loginProblem: String?

    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        recorder.start()

        loginProblem = openAtLogin()
        popover.behavior = .transient
        popover.delegate = self

        // MenuBarExtra opens on a left click only; this opens on both.
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        updates = recorder.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.updateItem() } }
        updateItem()
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            recorder.refresh()
            // A new view each time, so it always opens on Today and costs nothing while closed.
            let maxHeight = (button.window?.screen?.visibleFrame.height ?? 700) - 30
            let content = NSHostingController(rootView: MainView(
                recorder: recorder, loginProblem: loginProblem, maxHeight: maxHeight))
            content.sizingOptions = .preferredContentSize
            popover.contentViewController = content
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            content.view.window?.makeKey()
            // Without this the day switch takes the focus and arrow keys change the day.
            content.view.window?.makeFirstResponder(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) { popover.contentViewController = nil }

    private func updateItem() {
        let awake = durationText(Day(containing: recorder.now, history: recorder.history, now: recorder.now).awake)
        let symbol = recorder.problem == nil ? "sun.horizon.fill" : "exclamationmark.triangle.fill"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Timespent")
        item.button?.title = " \(awake)"
        item.button?.setAccessibilityLabel("Timespent, awake \(awake) today")
    }
}

/// Turning it off in System Settings wins: macOS keeps that choice when the app registers again.
private func openAtLogin() -> String? {
    guard Bundle.main.bundlePath.contains("/Applications/") else {
        return "Move Timespent to Applications to open it at login."
    }
    do {
        if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
    } catch {
        return "Could not open at login: \(error.localizedDescription)"
    }
    return nil
}
