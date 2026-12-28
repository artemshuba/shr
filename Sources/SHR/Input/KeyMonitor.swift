import AppKit
import SH1Game

/// Hands the keys of the window to the game.
///
/// Tracks physical key pairs before SwiftUI dispatches them. A release must still clear the original key after a modifier
/// or keyboard layout change.
@MainActor
final class KeyMonitor {
    private var monitor: Any?

    func start(for host: Session) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) {
            [weak host] event in
            guard let host else { return event }

            return Self.handle(event, for: host)
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns nil for the events that the game consumes.
    private static func handle(_ event: NSEvent, for host: Session) -> NSEvent? {
        if event.type == .flagsChanged {
            setRunning(event, for: host)
            return event
        }
        if let preset = KeyBindings.preset(for: event) {
            if event.type == .keyDown, !event.isARepeat { host.choose(preset) }
            return nil
        }
        if event.type == .keyDown, isForGame(event),
            host.pressQuickMenu(
                event.keyCode, text: event.charactersIgnoringModifiers,
                hasShift: event.modifierFlags.contains(.shift), isRepeat: event.isARepeat)
        {
            return nil
        }
        let actions = KeyBindings.actions(for: event.keyCode)
        guard !actions.isEmpty else { return event }

        if event.type == .keyUp {
            for action in actions { host.release(action, on: .keyboard) }
            return event
        }
        guard isForGame(event) else { return event }

        // An unused key would beep, which a paused game should not do.
        let accepted = actions.filter(host.accepts)
        guard !accepted.isEmpty else { return host.isPaused ? nil : event }

        setRunning(event, for: host)
        if !event.isARepeat { host.press(accepted, on: .keyboard) }
        return nil
    }

    private static func isForGame(_ event: NSEvent) -> Bool {
        event.window?.isKeyWindow == true && !(event.window?.firstResponder is NSTextView)
            && event.modifierFlags.isDisjoint(with: [.command, .control, .option])
    }

    private static func setRunning(_ event: NSEvent, for host: Session) {
        if event.modifierFlags.contains(.shift) {
            host.press(.run, on: .keyboard)
        } else {
            host.release(.run, on: .keyboard)
        }
    }
}
