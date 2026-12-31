import SwiftUI

struct RootView: View {
    let session: Session

    var body: some View {
        ZStack {
            Color.black
            if let game = session.game {
                LocationView(session: game, host: session)
                    .id(ObjectIdentifier(game))
            } else if let title = session.title {
                TitleView(title: title, host: session)
                    .id(ObjectIdentifier(title))
            } else if !session.loading {
                ContentUnavailableView {
                    Label("Silent Hill", systemImage: "opticaldisc")
                } description: {
                    Text("Select a European PlayStation disc image (SLES-01514) in BIN or BIN.ECM format.")
                } actions: {
                    Button("Open Disc Image…") { session.choose() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            if let screen = session.loadingScreen { LoadingView(screen: screen, options: session.options) }
            if let menu = session.quickMenu { QuickMenuView(menu: menu, host: session) }
            if session.isReadingFiles { ProgressView().controlSize(.small) }
        }
        // The place behind the loading screen has to get the keys as it appears.
        .disabled(session.loading && session.loadingScreen == nil)
        .alert("SHR", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: {
            Text(session.error ?? "")
        }
    }
}
