import SH1Game
import SH1Rendering
import SwiftUI

/// Custom. "Option" of the inventory opens the settings of this version instead of those of the original, which are
/// about a television and a console.
struct SettingsView: View {
    @Bindable var session: Session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let game = session.game, game.hasPresets {
                Picker("Graphics", selection: preset(in: game)) {
                    Text("Original").tag(GraphicsPreset?.some(.original))
                    Text("Enhanced").tag(GraphicsPreset?.some(.enhanced))
                    if game.preset == nil { Text("Custom").tag(GraphicsPreset?.none) }
                }
            }
            Picker("Sound", selection: $session.soundStyle) {
                Text("Original").tag(SoundStyle.original)
                Text("Enhanced").tag(SoundStyle.enhanced)
            }
            Picker("Movement", selection: $session.movement) {
                Text("Original").tag(MovementStyle.original)
                Text("Relative to Camera").tag(MovementStyle.cameraRelative)
            }
            Picker("Camera Look", selection: $session.lookStyle) {
                Text("Original").tag(LookStyle.original)
                Text("Limited").tag(LookStyle.limited)
                Text("Free").tag(LookStyle.free)
            }
            Picker("Controller Layout", selection: $session.padLayout) {
                Text("Original").tag(PadLayout.original)
                Text("Modern").tag(PadLayout.modern)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .onExitCommand { dismiss() }
    }

    private func preset(in game: LocationSession) -> Binding<GraphicsPreset?> {
        Binding(
            get: { game.preset },
            set: { preset in
                guard let preset else { return }

                do { try game.setPreset(preset) } catch { session.error = error.localizedDescription }
            })
    }
}
