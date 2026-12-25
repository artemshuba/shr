import SH1Assets

/// A picture takes the place of the world: Event_DisplayBgTexture, Event_DisplayMapMsgWithBg and
/// Event_DisplayMapMsgWithDimmedBg. The steps keep the numbers of the longest of them.
struct PictureShow: Sendable {
    enum Effect: Equatable, Sendable {
        case fade(BlackScreen.Fade, speed: Double)
        case leave
    }

    /// The light that a picture loses behind the second message: 6 of 16 are left.
    private static let dimmedShade = 10.0 / 16

    private let scene: PictureScene
    private var steps = EventSteps()
    /// Nil where a press does instead of a message.
    private var bright, dimmed: MessageReader?
    /// What the last tick asked for.
    private(set) var effects = [Effect]()

    /// Nil while the world still shows.
    var picture: StoryPicture? {
        guard (3...6).contains(steps.main) else { return nil }

        let isDimmed = dimmed != nil && steps.main > 4
        return StoryPicture(subject: .file(scene.file), shade: isDimmed ? Self.dimmedShade : 0)
    }
    /// Whether a press ends the picture or its page.
    var awaitsConfirmation: Bool { [4, 5].contains(steps.main) }
    var page: StoryPage? { reader?.page }
    var rollout: TextRollout? { reader?.rollout }

    private var reader: MessageReader? {
        switch steps.main {
        case 4: bright
        case 5: dimmed
        default: nil
        }
    }

    /// - Parameters:
    ///   - bright: The pages over the picture as it is.
    ///   - dimmed: The ones after them.
    init(_ scene: PictureScene, bright: [StoryPage], dimmed: [StoryPage]) {
        self.scene = scene
        self.bright = bright.isEmpty ? nil : MessageReader(bright)
        self.dimmed = dimmed.isEmpty ? nil : MessageReader(dimmed)
    }

    mutating func tick(raw: Int, confirm: Bool, screen: BlackScreen) {
        effects = []
        switch steps.main {
        case 0:
            effects.append(.fade(.covers, speed: Self.speed(scene.worldFade)))
            steps.increment()
        // The picture is there at once.
        case 1: steps.increment()
        case 2:
            if screen.isBlack { steps.increment() }
        case 3: fade(.reveals, screen)
        case 4:
            if bright?.tick(raw: raw, confirm: confirm) ?? confirm { steps.increment() }
        case 5:
            if dimmed?.tick(raw: raw, confirm: confirm) ?? true { steps.increment() }
        case 6: fade(.covers, screen)
        default: effects += [.fade(.reveals, speed: Self.speed(scene.worldFade)), .leave]
        }
    }

    /// Event_ScreenFadeCmd with ScreenFadeCmd_Auto.
    private mutating func fade(_ fade: BlackScreen.Fade, _ screen: BlackScreen) {
        if steps.command == 0 {
            effects.append(.fade(fade, speed: Self.speed(scene.pictureFade)))
            steps.increment(.command)
        } else if fade == .covers ? screen.isBlack : screen.isClear {
            steps.increment()
        }
    }

    /// - Parameter step: `g_ScreenFadeTimestep` in Q12, or zero for the usual one.
    private static func speed(_ step: Int) -> Double { step == 0 ? BlackScreen.usualSpeed : Double(step) / 4096 }
}
