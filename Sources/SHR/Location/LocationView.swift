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
        let bindings: [Int: SHCore.Control] = [
            kVK_ANSI_W: .forward, kVK_ANSI_A: .left, kVK_ANSI_S: .backward,
            kVK_ANSI_D: .right, kVK_ANSI_Q: .stepLeft, kVK_ANSI_E: .stepRight,
            kVK_ANSI_F: .farView,
        ]
        var combat: [Int: CombatKey] = [
            kVK_ANSI_Z: .aim, kVK_Space: .attack, kVK_ANSI_R: .reload,
        ]
        for (code, _, weapon) in combatWeapons { combat[code] = .select(weapon) }
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) {
            [weak session, weak host] event in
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
                    host?.loading == false
                else { return event }
                if !event.isARepeat { session.combatKey(key, down: true) }
                return nil
            }
            let skip = session.inCutscene && event.keyCode == kVK_Space
            let interact = session.controlling && event.keyCode == kVK_Return
            if (skip || interact) && event.type == .keyDown && event.window?.isKeyWindow == true
                && !(event.window?.firstResponder is NSTextView)
                && event.modifierFlags.intersection([.command, .control, .option]).isEmpty && host?.loading == false
            {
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
                host?.loading == false
            else { return event }
            session.running = event.modifierFlags.contains(.shift)
            if !event.isARepeat { session.key(key, down: true) }
            return nil
        }
    }
}

private let combatWeapons: [(code: Int, key: String, weapon: Weapon)] = [
    (kVK_ANSI_1, "1", .handgun), (kVK_ANSI_2, "2", .shotgun), (kVK_ANSI_3, "3", .pipe),
    (kVK_ANSI_4, "4", .rifle), (kVK_ANSI_5, "5", .knife), (kVK_ANSI_6, "6", .hammer),
    (kVK_ANSI_7, "7", .axe), (kVK_ANSI_8, "8", .katana), (kVK_ANSI_9, "9", .blaster),
    (kVK_ANSI_0, "0", .chainsaw), (kVK_ANSI_Minus, "-", .drill),
]

private struct CombatHUD: View {
    private static func name(_ weapon: Weapon) -> String {
        switch weapon {
        case .blaster: "Hyper Blaster"
        case .drill: "Rock drill"
        default: String(describing: weapon).capitalized
        }
    }

    private static let shortcuts = combatWeapons.map { "\($0.key)  \(name($0.weapon))" }

    let status: CombatStatus

    private var controls: String {
        if status.weapon == .drill { return "Z  Start / ready    W / S  Up / down    Space  Thrust    ⌘R  Restart" }
        if status.weapon == .chainsaw {
            return "Z  Start / ready    Space  Tap / hold    Tap again  Combo    ⌘R  Restart"
        }
        if status.weapon.isMelee { return "Z  Ready    Space  Tap / hold    Tap again  Combo    ⌘R  Restart" }
        if status.weapon == .blaster { return "Z  Aim    Space  Attack    ⌘R  Restart" }
        return "Z  Aim    Space  Attack    R  Reload    ⌘R  Restart"
    }

    private var ammunition: String {
        if let seconds = status.powerSeconds { return seconds > 0 ? " · \(seconds)s" : " · Off" }
        if status.weapon == .blaster {
            return " · " + String(describing: status.rules.blasterColor).capitalized
        }
        guard let rounds = status.rounds else { return "" }
        return " \(rounds) / \(status.reserve.map(String.init) ?? "∞")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 16) {
                Text("HP \(status.hp)").foregroundStyle(status.hurt || status.hp <= 30 ? .red : .white)
                Text("\(Self.name(status.weapon))\(ammunition)")
                Text("\(status.rules.opponents.name) \(status.enemies)")
                if status.hit { Text("Hit").foregroundStyle(.yellow) }
                if status.reloading { Text("Reloading…") }
            }
            .font(.system(.body, design: .monospaced, weight: .semibold))
            if status.hp == 0 || status.enemies == 0 {
                Text(status.hp == 0 ? "You died   ·   ⌘R  Restart" : "Area clear   ·   ⌘R  Restart")
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(Self.shortcuts.joined(separator: "    ")).fixedSize()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Self.shortcuts.prefix(6).joined(separator: "    "))
                        Text(Self.shortcuts.dropFirst(6).joined(separator: "    "))
                    }
                }
                .font(.caption).foregroundStyle(.white.opacity(0.82))
                Text(controls)
                    .font(.caption).foregroundStyle(.white.opacity(0.82))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6))
        .padding(16)
    }
}
