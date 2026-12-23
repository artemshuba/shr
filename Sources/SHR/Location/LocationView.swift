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
                if session.borderOpacity > 0 {
                    VStack(spacing: 0) {
                        Color.black.opacity(session.borderOpacity).frame(height: 46)
                        Color.clear.overlay(alignment: .bottom) {
                            if let line = session.subtitle {
                                subtitle(line)
                            }
                        }
                        Color.black.opacity(session.borderOpacity).frame(height: 46)
                    }.allowsHitTesting(false)
                }
            }
            .overlay { Color.black.opacity(session.blackOpacity).allowsHitTesting(false) }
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
                if let status = session.combatStatus, session.controlling {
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

    private func subtitle(_ line: String) -> some View {
        GeometryReader { proxy in
            // PAL cutscene rows run from -96 to +97. The last line spans +76..<+92.
            let unit = min(proxy.size.height / 193, proxy.size.width / 320)
            Group {
                if let bitmap = session.subtitleImage {
                    Image(decorative: bitmap, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: CGFloat(bitmap.width) * unit, height: CGFloat(bitmap.height) * unit)
                        .accessibilityLabel(line)
                } else {
                    Text(line).font(.system(size: 12 * unit, design: .serif))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                }
            }
            .shadow(color: .black.opacity(0.85), radius: unit / 2, y: unit / 2)
            .padding(.bottom, 5 * unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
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
        guard let action = KeyBindings.action(for: event.keyCode, inCombat: session.combatStatus != nil) else {
            return event
        }

        if event.type == .keyUp {
            host.release(action, on: .keyboard)
            return event
        }
        guard event.window?.isKeyWindow == true, !(event.window?.firstResponder is NSTextView),
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return event }
        // An unused key would beep, which a paused game should not do.
        guard host.accepts(action) else { return host.paused ? nil : event }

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
