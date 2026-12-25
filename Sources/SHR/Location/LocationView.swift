import AtomicBase
import SH1Game
import SwiftUI

struct LocationView: View {
    let session: LocationSession
    let host: Session
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var navigating: Bool
    @State private var movementMonitor: Any?
    // On macOS the scene phase stays active behind another app, so track the app as well.
    @State private var appIsActive = NSApplication.shared.isActive

    var body: some View {
        let inFront = scenePhase == .active && appIsActive
        let active = inFront && session.continuous
        let runtime = session.stage.output.runtime
        SceneView(runtime: runtime, renderingMode: active ? .continuous : .onDemand)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let screen = session.screen { StoryScreenView(screen: screen).allowsHitTesting(false) }
            }
            .overlay {
                if let cursor = session.cursor { StoryCursorView(cursor: cursor).allowsHitTesting(false) }
            }
            .overlay {
                StoryOverlay(
                    subtitle: session.subtitle, image: session.subtitleImage, choice: session.choiceImage,
                    choiceRow: session.choiceRow,
                    borderOpacity: session.borderOpacity, isFramed: session.isFramed
                )
                .allowsHitTesting(false)
            }
            .overlay { Color.black.opacity(session.blackOpacity).allowsHitTesting(false) }
            .overlay {
                Color.white.opacity(session.whiteOpacity).blendMode(.plusLighter).allowsHitTesting(false)
            }
            .overlay {
                if let image = session.movieImage {
                    ZStack {
                        Color.black
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFit()
                    }.allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let status = session.combatStatus, session.controlling, !session.showsMenu {
                    CombatHUD(
                        status: status, gamepad: host.device == .gamepad ? host.gamepad : nil,
                        padLayout: host.padLayout
                    )
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if active && host.showFPS { FrameRate(runtime: runtime) }
            }
            .overlay {
                if host.paused {
                    Text("PAUSED")
                        .font(.system(.title, design: .monospaced, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay { MapLookSurface(session: session, focus: { navigating = true }) }
            .focusable()
            .focusEffectDisabled()
            .focused($navigating)
            .onAppear {
                navigating = true
                runtime.requestRender()
            }
            .onChange(of: inFront, initial: true) { host.setActive(inFront) }
            .onChange(of: navigating, initial: true) { monitorMovement(navigating) }
            .onDisappear {
                monitorMovement(false)
                session.isPaused = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                appIsActive = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                appIsActive = false
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                session.stopMoving()
            }
    }

    // Track physical key pairs before SwiftUI dispatch. A release must still
    // clear the original key after a modifier or keyboard layout change.
    private func monitorMovement(_ enabled: Bool) {
        if let movementMonitor {
            NSEvent.removeMonitor(movementMonitor)
            self.movementMonitor = nil
        }
        session.stopMoving()
        guard enabled else { return }
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) {
            [weak session, weak host] event in
            guard let session, let host else { return event }
            return handleKey(event, session: session, host: host)
        }
    }

    /// Returns nil for the events that the game consumes.
    private func handleKey(_ event: NSEvent, session: LocationSession, host: Session) -> NSEvent? {
        if event.type == .flagsChanged {
            setRunning(event, host: host)
            return event
        }
        let actions = KeyBindings.actions(for: event.keyCode)
        guard !actions.isEmpty else { return event }

        if event.type == .keyUp {
            for action in actions { host.release(action, on: .keyboard) }
            return event
        }
        guard event.window?.isKeyWindow == true, !(event.window?.firstResponder is NSTextView),
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return event }
        // An unused key would beep, which a paused game should not do.
        guard let action = actions.first(where: host.accepts) else { return host.paused ? nil : event }

        setRunning(event, host: host)
        if !event.isARepeat { host.press(action, on: .keyboard) }
        return nil
    }

    private func setRunning(_ event: NSEvent, host: Session) {
        if event.modifierFlags.contains(.shift) {
            host.press(.run, on: .keyboard)
        } else {
            host.release(.run, on: .keyboard)
        }
    }
}
