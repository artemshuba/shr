import AtomicBase
import Carbon.HIToolbox
import SHCore
import SwiftUI

struct LocationView: View {
    let session: LocationSession
    let host: Session
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var navigating: Bool
    @State private var movementMonitor: Any?

    var body: some View {
        let active = scenePhase == .active && session.continuous
        let runtime = session.stage.output.runtime
        SceneView(runtime: runtime, renderingMode: active ? .continuous : .onDemand)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if session.inOpening {
                    VStack(spacing: 0) {
                        Color.black.frame(height: 46)
                        Spacer()
                        Color.black.frame(height: 46)
                    }.allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if active && host.showFPS { FrameRate(runtime: runtime) }
            }
            .overlay(alignment: .bottom) {
                if let line = session.subtitle {
                    Text(line).font(.system(size: 19, weight: .medium, design: .serif))
                        .foregroundStyle(.white).shadow(color: .black, radius: 2, y: 1)
                        .padding(.horizontal, 18).padding(.bottom, 12)
                        .multilineTextAlignment(.center)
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
            .onChange(of: navigating, initial: true) { monitorMovement(navigating) }
            .onDisappear { monitorMovement(false) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                session.stopMoving()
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
        let bindings: [Int: SHCore.Control] = [
            kVK_ANSI_W: .forward, kVK_ANSI_A: .left, kVK_ANSI_S: .backward,
            kVK_ANSI_D: .right, kVK_ANSI_Q: .stepLeft, kVK_ANSI_E: .stepRight,
            kVK_ANSI_F: .farView
        ]
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak session, weak host] event in
            guard let session else { return event }
            if event.type == .flagsChanged {
                session.running = event.modifierFlags.contains(.shift)
                return event
            }
            if session.inOpening && event.keyCode == kVK_Space && event.type == .keyDown &&
                event.window?.isKeyWindow == true && !(event.window?.firstResponder is NSTextView) &&
                event.modifierFlags.intersection([.command, .control, .option]).isEmpty && host?.loading == false {
                if !event.isARepeat { session.skipOpening() }
                return nil
            }
            guard let key = bindings[Int(event.keyCode)] else { return event }
            if key == .farView && !session.controlling { return event }
            if event.type == .keyUp {
                guard session.keys.contains(key) else { return event }
                session.key(key, down: false)
                return nil
            }
            guard event.window?.isKeyWindow == true, !(event.window?.firstResponder is NSTextView),
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  host?.loading == false else { return event }
            session.running = event.modifierFlags.contains(.shift)
            if !event.isARepeat { session.key(key, down: true) }
            return nil
        }
    }
}
