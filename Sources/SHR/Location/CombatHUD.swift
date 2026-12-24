import SH1Assets
import SH1Game
import SHInput
import SwiftUI

struct CombatHUD: View {
    private static let shortcuts = KeyBindings.weapons.map { "\($0.key)  \(name($0.weapon))" }
    private static let gap = "    "

    let status: CombatStatus
    /// The controller to name buttons after, or nil to show keys.
    let gamepad: GamepadMonitor?
    let padLayout: PadLayout

    private var controls: Text {
        var hints: [Text]
        switch status.weapon {
        case .drill:
            let direction = Text(gamepad == nil ? "W / S" : "↑ / ↓")
            hints = [
                hint(.aim, "Start / ready"), Text("\(direction)  Up / down"), hint(.attack, "Thrust"),
            ]
        case .chainsaw: hints = [hint(.aim, "Start / ready"), hint(.attack, "Tap / hold"), Text("Tap again  Combo")]
        case .blaster: hints = [hint(.aim, "Aim"), hint(.attack, "Attack")]
        case let weapon where weapon.isMelee:
            hints = [hint(.aim, "Ready"), hint(.attack, "Tap / hold"), Text("Tap again  Combo")]
        default: hints = [hint(.aim, "Aim"), hint(.attack, "Attack"), hint(.reload, "Reload")]
        }
        if let isOn = status.flashlight { hints.append(hint(.flashlight, isOn ? "Light off" : "Light on")) }
        if gamepad != nil && padLayout == .modern { hints.append(Text("Right stick  Switch target")) }
        // On a controller the pause button restarts only once the fight is over.
        if gamepad == nil { hints.append(restart) }
        return joined(hints)
    }

    private var restart: Text {
        gamepad == nil ? Text("⌘R  Restart") : hint(.pause, "Restart")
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
                if status.rules.opponents.areReady {
                    Text("\(status.rules.opponents.name) \(status.enemies)")
                } else {
                    Text(status.rules.opponents.title)
                }
                if status.hit { Text("Hit").foregroundStyle(.yellow) }
                if status.reloading { Text("Reloading…") }
            }
            .font(.system(.body, design: .monospaced, weight: .semibold))
            if status.isOver {
                Text("\(Text(status.hp == 0 ? "You died" : "Area clear"))   ·   \(restart)")
            } else {
                weapons.font(.caption).foregroundStyle(.white.opacity(0.82))
                controls.font(.caption).foregroundStyle(.white.opacity(0.82))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6))
        .padding(16)
    }

    @ViewBuilder private var weapons: some View {
        if gamepad == nil {
            ViewThatFits(in: .horizontal) {
                Text(Self.shortcuts.joined(separator: Self.gap)).fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.shortcuts.prefix(6).joined(separator: Self.gap))
                    Text(Self.shortcuts.dropFirst(6).joined(separator: Self.gap))
                }
            }
        } else {
            joined([hint(.nextWeapon, "Next weapon"), hint(.previousWeapon, "Previous")])
        }
    }

    private static func name(_ weapon: Weapon) -> String {
        switch weapon {
        case .blaster: "Hyper Blaster"
        case .drill: "Rock drill"
        default: String(describing: weapon).capitalized
        }
    }

    private func hint(_ action: PlayerAction, _ title: String) -> Text {
        guard let gamepad else { return Text("\(KeyBindings.label(for: action) ?? "")  \(title)") }
        guard let symbol = padLayout.button(for: action).flatMap(gamepad.symbolName) else { return Text(title) }

        return Text("\(Image(systemName: symbol))  \(title)")
    }

    private func joined(_ hints: [Text]) -> Text {
        hints.dropFirst().reduce(hints.first ?? Text("")) { Text("\($0)\(Self.gap)\($1)") }
    }
}
