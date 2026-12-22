import SwiftUI
import Carbon.HIToolbox
import DiscKit
import SHRGame
import SHRRendering

struct LocationView: View {
    @Bindable var session: LocationSession
    let host: Session
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var navigating: Bool
    @State private var movementMonitor: Any?

    var body: some View {
        let active = scenePhase == .active && (session.controlling || !session.keys.isEmpty)
        VStack(spacing: 0) {
            mapHeader(session.map)
            Divider()
            session.stage.viewport(continuous: active)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { MapLookSurface(session: session, focus: { navigating = true }) }
                .focusable()
                .focusEffectDisabled()
                .focused($navigating)
                .onAppear { navigating = true }
                .onChange(of: navigating, initial: true) { monitorMovement(navigating) }
                .onDisappear { monitorMovement(false) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    session.stopMoving()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                    session.stopMoving()
                }
            Divider()
            mapControls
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
        let bindings: [Int: SHRGame.Control] = [
            kVK_ANSI_W: .forward, kVK_ANSI_A: .left, kVK_ANSI_S: .backward,
            kVK_ANSI_D: .right, kVK_ANSI_Q: .stepLeft, kVK_ANSI_E: .stepRight
        ]
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak session, weak host] event in
            guard let session else { return event }
            if event.type == .flagsChanged {
                session.running = event.modifierFlags.contains(.shift)
                return event
            }
            guard let key = bindings[Int(event.keyCode)] else { return event }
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

    private func mapHeader(_ map: MapScene) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(map.location.rawValue).font(.title3.bold())
                Text("\(map.chunks) sectors   ·   \(map.instances) objects   ·   \(map.triangles) triangles")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if map.location == .town {
                Picker("Mode", selection: Binding(get: { session.controlling }, set: {
                    session.controlHarry($0)
                    navigating = true
                })) {
                    Text("Harry").tag(true)
                    Text("Free camera").tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 174)
            }
            Toggle("Fog", isOn: $session.fog).toggleStyle(.switch).controlSize(.small)
                .onChange(of: session.fog) { session.render() }
            Button { host.export() } label: { Image(systemName: "camera") }.help("Save location view")
        }.padding(.horizontal, 20).frame(height: 70)
    }

    private var mapControls: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if session.controlling {
                    Text("W / S  Walk    ·    A / D  Turn    ·    Shift  Run").font(.callout)
                    Text("Q / E  Sidestep    ·    Q + E  Quick turn    ·    Drag to look")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Drag to look    ·    WASD to move    ·    Q / E down and up").font(.callout)
                    let p = session.position
                    Text(String(format: "X %.1f   Y %.1f   Z %.1f m", p.x, p.y, -p.z))
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Slider(value: $session.fov, in: 35...90) { Text("FOV") }
                .frame(width: 138).onChange(of: session.fov) { session.render() }
            Button("Reset") { session.reset(); navigating = true }
        }.padding(.horizontal, 20).frame(height: 76)
    }
}
