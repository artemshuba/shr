import AtomicBase
import Carbon.HIToolbox
import SHCore
import SH1Assets
import SH1Game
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
                    CombatHUD(status: status).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if active && host.showFPS { FrameRate(runtime: runtime) }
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
        let bindings: [Int: SHCore.Control] = [
            kVK_ANSI_W: .forward, kVK_ANSI_A: .left, kVK_ANSI_S: .backward,
            kVK_ANSI_D: .right, kVK_ANSI_Q: .stepLeft, kVK_ANSI_E: .stepRight,
            kVK_ANSI_F: .farView
        ]
        let combat: [Int: CombatKey] = [
            kVK_ANSI_1: .select(.handgun), kVK_ANSI_2: .select(.shotgun), kVK_ANSI_3: .select(.pipe),
            kVK_ANSI_4: .select(.rifle),
            kVK_ANSI_Z: .aim, kVK_Space: .attack, kVK_ANSI_R: .reload
        ]
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak session, weak host] event in
            guard let session else { return event }
            if event.type == .flagsChanged {
                session.running = event.modifierFlags.contains(.shift)
                return event
            }
            if session.controlling, session.combatStatus != nil, let key = combat[Int(event.keyCode)] {
                if event.type == .keyUp {
                    session.combatKey(key, down: false)
                    return event
                }
                guard event.window?.isKeyWindow == true, !(event.window?.firstResponder is NSTextView),
                      event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                      host?.loading == false else { return event }
                if !event.isARepeat { session.combatKey(key, down: true) }
                return nil
            }
            let skip = session.inCutscene && event.keyCode == kVK_Space
            let interact = session.controlling && event.keyCode == kVK_Return
            if (skip || interact) && event.type == .keyDown &&
                event.window?.isKeyWindow == true && !(event.window?.firstResponder is NSTextView) &&
                event.modifierFlags.intersection([.command, .control, .option]).isEmpty && host?.loading == false {
                if !event.isARepeat {
                    if skip { session.skipCutscene() } else { session.interact() }
                }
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

private struct CombatHUD: View {
    let status: CombatStatus

    private var ammunition: String {
        guard let rounds = status.rounds else { return "" }
        return " \(rounds) / \(status.reserve.map(String.init) ?? "∞")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 16) {
                Text("HP \(status.hp)").foregroundStyle(status.hurt || status.hp <= 30 ? .red : .white)
                Text("\(String(describing: status.weapon).capitalized)\(ammunition)")
                Text("Groaners \(status.enemies)")
                if status.hit { Text("Hit").foregroundStyle(.yellow) }
                if status.reloading { Text("Reloading…") }
            }
            .font(.system(.body, design: .monospaced, weight: .semibold))
            if status.hp == 0 || status.enemies == 0 {
                Text(status.hp == 0 ? "You died   ·   ⌘R  Restart" : "Area clear   ·   ⌘R  Restart")
            } else {
                Text("1  Handgun    2  Shotgun    3  Pipe     ·     Z  Aim    Space  Attack    R  Reload    ⌘R  Restart")
                    .font(.caption).foregroundStyle(.white.opacity(0.82))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6))
        .padding(16)
    }
}
