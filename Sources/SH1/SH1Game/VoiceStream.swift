import SH1Assets

/// The voices as the sound driver of the original plays them from the disc, one at a time: the task pool of sd_call.c.
///
/// A voice does not begin as the game asks for it. The last one fades out first, and then the disc looks for the new
/// one. A page of a conversation shows once that is done, so its text and its voice begin together.
struct VoiceStream: Sendable {
    /// `e_AudioStreamingState`: what Sd_AudioStreamingCheck tells the game. SHR has its instruments at once, so the
    /// state for loading them, 2, does not come up.
    enum State: Int, Sendable {
        case isSilent = 0
        /// A voice is on, or the last one has not left the disc yet.
        case plays = 1
        /// The disc goes to a voice that a scene needs soon.
        case prepares = 3
        /// The next voice waits for the disc.
        case isPending = 4
        case works = 5
    }

    /// Where the voice stands in ``MapScene``.
    enum Source: Equatable, Sendable {
        /// Among the voices of ``MapScene/media``.
        case cue(Int)
        /// Its number for SD_Call.
        case command(Int)
    }

    /// A row of `gSDXATable`.
    struct Line: Equatable, Sendable {
        let source: Source
        /// `volumeXaToSet`
        let volume: Int
        /// Q12 seconds after which the driver ends the voice: `xaAudioLength`.
        let length: Int
    }

    /// The numbers of the original are 1, 2 and 6.
    private enum Task { case play, stop, prepare }

    /// `e_XaStopState`
    private enum Stop { static let mutes = 1, pauses = 2, cleansUp = 3 }

    /// `e_XaLoadState`. The steps between them only pass commands to the drive.
    private enum Load { static let seeks = 5, reads = 6, plays = 7 }

    /// The states of Sd_XaPreLoadAudio.
    private enum Preparation { static let seeks = 5, pauses = 6 }

    /// What every step of a stop takes away from the volume, and the volume that ends the fade.
    private static let fade = 24, quiet = 2
    /// Q12 seconds that the drive needs to get to another place: eight blanks of the television more than a command
    /// takes, as PCSX-Redux has them between two lines in the café.
    private static let seekTime = 8 * MapVisit.worldlessLength

    /// `g_Sd_TaskPool`. The first one is at work.
    private var tasks = [Task]()
    /// The state of the task that is at work.
    private var step = 0
    /// `xaAudioIdxCheck` and `xaAudioIdx`. The second one has a value from the call on.
    private var next: Line?, current: Line?
    /// `volumeXa`, and what it has been as the voice began.
    private var volume = 0, fullVolume = 0
    /// `g_Sd_XaTaskPending`
    private var isPending = false
    /// `isXaNotPlaying`: whether somebody has already asked for the end of the voice.
    private var isStopping = false
    /// Q12 seconds since the voice has begun.
    private var elapsed = 0
    /// Where the head of the drive is, and Q12 seconds until it gets there.
    private var head: Source?, seekLeft = 0
    /// Q12 seconds since the last picture. The driver takes one step for each.
    private var phase = 0

    /// The voice that begins in this tick.
    private(set) var beginning: Line?
    /// Whether the last voice is gone from this tick on.
    private(set) var falls = false
    /// How loud the voice is, as a share of its own volume.
    private(set) var level: Float = 1

    /// Sd_AudioStreamingCheck
    var state: State {
        if current != nil { return .plays }
        if tasks.first == .prepare && step > 0 { return .prepares }
        if isPending { return .isPending }
        return tasks.isEmpty ? .isSilent : .works
    }

    // MARK: - Requests

    /// Sd_XaAudioPlayTaskAdd
    mutating func play(_ line: Line) {
        next = line
        elapsed = 0
        add(.stop)
        // Taking the last request away would clear the mark of this one.
        isPending = true
        current = line
        add(.play)
    }

    /// Sd_XaAudioStopTaskAdd, which is SD_Call(19).
    mutating func stop() {
        add(.stop)
        isStopping = true
    }

    /// Sd_XaPreLoadAudioTaskAdd. The disc goes to a voice that comes soon.
    mutating func prepare(_ line: Line) {
        next = line
        if current != nil { add(.stop) }
        isPending = true
        add(.prepare)
    }

    /// Sd_TaskPoolAdd. A task that already waits goes to the end, and a stop takes the voice that waits away.
    private mutating func add(_ task: Task) {
        let active = tasks.prefix(1)
        var waiting = tasks.dropFirst()
        if task == .stop && waiting.contains(.play) {
            waiting.removeAll { $0 == .play }
            isPending = false
        }
        waiting.removeAll { $0 == task }
        tasks = active + waiting + [task]
    }

    // MARK: - Each tick

    /// - Parameters:
    ///   - raw: Q12 seconds.
    ///   - picture: Q12 seconds of a picture of the original.
    mutating func tick(raw: Int, picture: Int) {
        beginning = nil
        falls = false
        elapsed += raw
        phase += raw
        while phase >= picture {
            phase -= picture
            execute(picture: picture)
        }
    }

    /// Sd_TaskPoolExecute
    private mutating func execute(picture: Int) {
        let isIdle = tasks.isEmpty
        switch tasks.first {
        case .stop: advanceStop()
        case .play: advancePlay(picture: picture)
        case .prepare: advancePreparation(picture: picture)
        case nil: break
        }

        guard isIdle, let current, elapsed > current.length else { return }

        if !isStopping { stop() }
        elapsed = 0
    }

    /// Sd_XaAudioStop
    private mutating func advanceStop() {
        switch step {
        case Stop.mutes:
            volume = 0
            level = 0
            falls = true
            step += 1
        case Stop.pauses: step += 1
        case Stop.cleansUp:
            current = nil
            endTask()
        default:
            show(volume)
            volume -= Self.fade
            if volume < Self.quiet { step = Stop.mutes }
        }
    }

    /// Sd_XaAudioPlay
    private mutating func advancePlay(picture: Int) {
        switch step {
        case 0:
            volume = next?.volume ?? 0
            fullVolume = volume
            step += 1
        case Load.seeks: seek(picture: picture)
        case Load.reads:
            isPending = false
            step += 1
        case Load.plays:
            current = next
            beginning = next
            level = 1
            elapsed = 0
            isStopping = false
            // The head goes along with the voice.
            head = nil
            endTask()
        default: step += 1
        }
    }

    /// Sd_XaPreLoadAudio
    private mutating func advancePreparation(picture: Int) {
        switch step {
        case Preparation.seeks: seek(picture: picture)
        case Preparation.pauses:
            isPending = false
            endTask()
        default: step += 1
        }
    }

    /// CdlSeekL, which the driver repeats until the head is there.
    private mutating func seek(picture: Int) {
        if head != next?.source {
            head = next?.source
            seekLeft = Self.seekTime
        }
        guard seekLeft > 0 else {
            step += 1
            return
        }

        seekLeft -= picture
    }

    /// Sd_TaskPoolUpdate
    private mutating func endTask() {
        tasks.removeFirst()
        step = 0
    }

    private mutating func show(_ volume: Int) {
        guard fullVolume > 0 else { return }

        level = Float(max(volume, 0)) / Float(fullVolume)
    }
}
