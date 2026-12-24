import Combine
import ServiceManagement
import SwiftUI

@main
@MainActor
final class TimespentApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let delegate = TimespentApp()

    private let recorder = Recorder()
    private let popover = NSPopover()
    /// Invisible and fixed where the icon was on opening. A menu bar that hides itself takes the icon off screen,
    /// and a popover attached to the icon then jumps as soon as its size changes.
    private let anchor = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        anchor.isOpaque = false
        anchor.backgroundColor = .clear
        anchor.ignoresMouseEvents = true
        anchor.level = .statusBar
        anchor.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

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
        if popover.isShown {
            popover.performClose(nil)
        } else {
            guard let button = item.button, let window = button.window, let view = anchor.contentView,
                  let screen = window.screen ?? NSScreen.main else { return }
            recorder.refresh()
            // A new view each time, so it always opens on Today and costs nothing while closed.
            let maxHeight = screen.visibleFrame.height - 30
            let content = NSHostingController(rootView: MainView(
                recorder: recorder, loginProblem: loginProblem, maxHeight: maxHeight))
            content.sizingOptions = .preferredContentSize
            popover.contentViewController = content
            NSApp.activate(ignoringOtherApps: true)
            var frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            frame.origin.y = min(frame.origin.y, screen.frame.maxY - frame.height) // Already hidden: use the screen edge.
            anchor.setFrame(frame, display: false)
            anchor.orderFrontRegardless()
            popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            content.view.window?.makeKey()
            // Without this the day switch takes the focus and arrow keys change the day.
            content.view.window?.makeFirstResponder(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        anchor.orderOut(nil)
    }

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
