import AtomicBase
import SH1Game
import SwiftUI

struct LocationView: View {
    let session: LocationSession
    let host: Session
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var navigating: Bool
    @State private var keys = KeyMonitor()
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
            .screenPosition(host.options)
            .overlay(alignment: .bottomLeading) {
                if let status = session.combatStatus, session.controlling, !session.showsMenu {
                    CombatHUD(
                        status: status, gamepad: host.device == .gamepad ? host.gamepad : nil,
                        padMap: host.padMap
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

    private func monitorMovement(_ enabled: Bool) {
        session.stopMoving()
        if enabled { keys.start(for: host) } else { keys.stop() }
    }
}
