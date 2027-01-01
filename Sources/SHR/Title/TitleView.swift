import SwiftUI

/// The pictures that come before the first map.
struct TitleView: View {
    /// The picture of the original. Its pixels are as wide as they are high.
    private static let proportions: CGFloat = 4.0 / 3

    let title: TitleSession
    let host: Session
    @Environment(\.scenePhase) private var scenePhase
    @State private var keys = KeyMonitor()
    // On macOS the scene phase stays active behind another app, so track the app as well.
    @State private var appIsActive = NSApplication.shared.isActive

    var body: some View {
        let inFront = scenePhase == .active && appIsActive
        TimelineView(.animation(paused: !inFront)) { timeline in
            content.onChange(of: timeline.date) { last, now in
                title.tick(seconds: now.timeIntervalSince(last))
            }
        }
        .onChange(of: inFront, initial: true) { host.setActive(inFront) }
        .onAppear { keys.start(for: host) }
        .onDisappear { keys.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appIsActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            appIsActive = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            title.releaseAll()
        }
    }

    private var content: some View {
        ZStack {
            // Screen_FadeUpdate takes the same amount from every pixel.
            ZStack {
                title.isWhite ? Color.white : .black
                if let picture = title.picture {
                    Image(decorative: picture, scale: 1)
                        .resizable()
                        .aspectRatio(Self.proportions, contentMode: .fit)
                }
            }
            .brightness(-title.blackOpacity)
            // The picture stays black while a movie has the screen.
            if let movie = title.movieImage { Image(decorative: movie, scale: 1).resizable().scaledToFit() }
        }
        .screenPosition(host.options)
        .allowsHitTesting(false)
    }
}
