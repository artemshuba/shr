import SH1Assets
import SHCore

/// A scene of MAP7_S03 after one of the last fights. ``World`` does what it asks for.
///
/// The steps of each one keep the numbers of the original. One that falls through runs the next one on the same tick.
protocol LastScene: Sendable {
    /// What the last tick asked for.
    var effects: [LastSceneEffect] { get }
    var shot: SceneTrack.Shot { get }
    var harryPlace: SceneTrack.Place { get }
    var stage: LastStage { get }
    /// What falls and burns after this tick. Nil once nothing new comes.
    var fires: FallingFires.Order? { get }
    var subtitle: String? { get }
    var rollout: TextRollout? { get }
    /// Vibration_Rumble. Whether the controller shakes.
    var shakes: Bool { get }

    mutating func completeLine()

    mutating func tick(_ moment: LastSceneMoment, player: inout TownPlayer)
}

extension LastScene {
    var subtitle: String? { nil }
    var rollout: TextRollout? { nil }

    mutating func completeLine() {}
}

/// What a tick of a ``LastScene`` knows of the world.
struct LastSceneMoment: Sendable {
    /// Q12 seconds
    let raw: Int
    /// Whether the body of the boss lies still.
    var hasFallen = false
    /// Whether nothing of the picture is left behind black, or behind white.
    var isBlack = false, isWhite = false
    /// Whether the song still gives way to another one.
    var isChangingSong = false
    /// What the voices do.
    var voices = VoiceStream.State.isSilent

    var seconds: Double { Double(raw) / 4096 }
}

/// What a ``LastScene`` asks of the world.
enum LastSceneEffect: Equatable, Sendable {
    /// The body of the Incubator does nothing but sink from now on.
    case fells
    /// func_800DD9F8. The Incubus has died.
    case kills
    /// The light around the boss changes, func_800E1788.
    case glows(Halo.Look)
    /// A voice of ``MapScene/media``.
    case speaks(Int)
    /// Sd_XaPreLoadAudioPreTaskAdd
    case preparesVoice(Int)
    /// SD_Call(19)
    case stopsVoice
    /// Harry takes a step.
    case steps
    /// The pool of the fire is new, func_800D947C, and embers burst around a place, func_800D7E50.
    case burns(around: SIMD3<Float>?)
    /// Nothing is left of the boss.
    case removesBoss
    /// A sound that goes on, and its end. Each comes from everywhere at its full volume.
    case hums(CombatCue), hushes(CombatCue)
    /// Bgm_CrossfadeToTrack
    case changesSong(Int)
    case sets(Int)
    /// The picture turns black or comes back, at the usual speed.
    case covers, reveals
    /// It turns white at a speed in shares of the picture a second.
    case whitens(Double)
    case leaves
}

/// What a ``LastScene`` shows besides Harry on the last tick.
struct LastStage: Sendable {
    /// Where the boss of the fight is.
    var boss = SceneTrack.Place.origin
    /// How much of its light is gone, Q12, and whether it lets the light behind it through.
    var bossFade = 0, bossGlows = false
    /// The light, and the point that it shines at.
    var lamp = SceneTrack.Place.origin, litPlace = SceneTrack.Place.origin
    /// `g_SysWork.lightIntensity`, Q12.
    var intensity = 4096
    /// How far the light of the other world has given way to a grey haze, Q12. Nil for the light of the fight.
    var haze: Int?
    var figures = [StoryFigure]()
    var parts = [MovingPart]()
    var holdsBaby = false, hidesHarry = false
    /// Whether the black bars go away.
    var opensBars = false
    var snows = false

    /// "LIGHT" and "L_INT" of a track.
    mutating func shine(_ track: SceneTrack, at time: Int) {
        lamp = track.place(of: "LIGHT", at: time) ?? lamp
        litPlace = track.place(of: "L_INT", at: time) ?? litPlace
    }
}
