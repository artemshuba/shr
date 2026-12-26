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
            if session.loading { ProgressView().controlSize(.small) }
        }
        .disabled(session.loading)
        .sheet(isPresented: Binding(get: { session.showsSettings }, set: { session.showsSettings = $0 })) {
            SettingsView(session: session)
        }
        .alert("SHR", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: {
            Text(session.error ?? "")
        }
    }
}
