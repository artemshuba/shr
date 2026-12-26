import SH1Assets
import SHCore

/// Plays the clips of a scripted figure: `Anim_BlendLinear`, `Anim_PlayOnce` and `Anim_PlayLoop`.
struct SceneFigure: Sendable {
    /// What a tick makes heard.
    struct Noise: Sendable {
        var sounds = [StorySounds.Cue]()
        var hasStepped = false
    }

    private(set) var clip: SceneClip
    private(set) var blend = PoseBlend()
    /// Keys since the first one of the clip. A clip that runs backward begins at its last one.
    private var progress = 0.0
    /// The sounds of the clip that have played, by their places in it.
    private var played = Set<Int>()
    /// Survive a change of clips, as the flags of the original do.
    private var hasFirstContact = false, hasSecondContact = false

    /// The key that the clip has reached.
    var key: Int { clip.keys.lowerBound + Int(progress) }
    /// Whether the clip has taken over from the one before it.
    var isActive: Bool { blend.weight == 1 }
    /// AnimPlaybackState_End.
    var isOver: Bool { isActive && !clip.loops && progress == (clip.rate < 0 ? 0 : clip.length) }
    var sample: PoseSample {
        let next = key < clip.keys.upperBound ? key + 1 : clip.loops ? clip.keys.lowerBound : key
        return PoseSample(frame: key, next: next, fraction: Float(progress - progress.rounded(.down)))
    }

    init(_ clip: SceneClip) { self.clip = clip }

    /// Somebody whom no scene has directed yet, in the middle of a pose.
    init(holding pose: PoseSample) { clip = SceneClip(keys: pose.frame...max(pose.frame, pose.next), rate: 0) }

    mutating func play(_ next: SceneClip) {
        blend = next.blendRate == nil ? PoseBlend() : PoseBlend(from: sample, weight: 0)
        clip = next
        progress = next.rate < 0 ? next.length : 0
        played = []
    }

    /// Goes on with the same clip at another speed.
    mutating func pace(_ rate: Double) { clip.rate = rate }

    /// The figure as the picture shows it.
    func shown(
        _ model: CharacterModel, at place: SceneTrack.Place, look: BodyLook = .solid, fade: Float = 0
    ) -> StoryFigure {
        StoryFigure(
            model: model, position: place.position, yaw: place.yaw, sample: sample, blend: blend, look: look,
            fade: fade)
    }

    /// The controller listens to the keys before the animation moves on.
    mutating func advance(seconds: Double) -> Noise {
        guard isActive else {
            blend.advance(by: Float(seconds * (clip.blendRate ?? 0)))
            return Noise()
        }

        let noise = listen()
        progress += seconds * clip.rate
        if clip.loops {
            let count = clip.length + 1
            progress = (progress + count).truncatingRemainder(dividingBy: count)
        } else {
            progress = min(max(progress, 0), clip.length)
        }
        return noise
    }

    private mutating func listen() -> Noise {
        var noise = Noise()
        for (index, sound) in clip.sounds.enumerated() {
            if key < sound.key {
                played.remove(index)
            } else if played.insert(index).inserted {
                noise.sounds.append(sound.cue)
            }
        }
        if let contacts = clip.contacts {
            let later = key > contacts.first ? clip.laterContacts : nil
            noise.hasStepped = strikes(later ?? contacts)
        }
        return noise
    }

    /// Player_FootstepSfxPlay and Npc_FootstepSoundPlay. One update makes one step at most.
    private mutating func strikes(_ contacts: SceneClip.Contacts) -> Bool {
        if key < contacts.second {
            hasSecondContact = false
        } else if !hasSecondContact {
            hasSecondContact = true
            return true
        }

        if key < contacts.first {
            hasFirstContact = false
        } else if !hasFirstContact {
            hasFirstContact = true
            return true
        }
        return false
    }
}
