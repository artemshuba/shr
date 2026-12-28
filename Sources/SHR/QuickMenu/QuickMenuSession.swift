import CoreGraphics
import Observation
import SH1Assets
import SH1Game
import SH1Rendering
import SHCore

/// The ``QuickMenu`` while it is open, with its picture.
@MainActor @Observable
final class QuickMenuSession {
    private(set) var image: CGImage?
    @ObservationIgnored private(set) var menu: QuickMenu
    @ObservationIgnored private let painter: QuickMenuPainter
    @ObservationIgnored private var steering = PadSteering()

    init(_ menu: QuickMenu, font: Atlas, pad: GamepadState) {
        self.menu = menu
        painter = QuickMenuPainter(font: font)
        // A direction that Harry walks in is no choice.
        _ = steering.update(pad, seconds: 0)
        paint()
    }

    /// - Returns: What the player asks of the host.
    func press(_ key: QuickMenuKey) -> SettingsRequest? {
        defer { paint() }

        switch key {
        case .up: menu.move(by: -1)
        case .down: menu.move(by: 1)
        case .left: return menu.choose(by: -1)
        case .right: return menu.choose(by: 1)
        case .nextSection: menu.jump(by: 1)
        case .previousSection: menu.jump(by: -1)
        case .choose: return menu.choose()
        case .erase: menu.erase()
        case .type(let character): menu.type(character)
        case .close: break
        }
        return nil
    }

    func update(_ sections: [QuickMenu.Section]) {
        menu.update(sections)
        paint()
    }

    /// Called with every change of the controller and once per display update.
    ///
    /// - Returns: The direction that counts now, if any.
    func steer(_ pad: GamepadState, seconds: Double) -> QuickMenuKey? { steering.update(pad, seconds: seconds) }

    private func paint() {
        let picture = painter.picture(of: menu)
        image = CGImage.make(width: picture.width, height: picture.height, data: picture.rgba)
    }
}
