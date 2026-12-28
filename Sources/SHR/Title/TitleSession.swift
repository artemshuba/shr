import CoreGraphics
import Observation
import SH1Assets
import SH1Game
import SH1Rendering
import SHCore

/// Runs the ``FrontEnd`` with its pictures, movies and sounds.
@MainActor @Observable
final class TitleSession {
    private(set) var picture: CGImage?
    private(set) var movieImage: CGImage?
    private(set) var blackOpacity = 1.0
    /// Whether the picture goes on in white beside its edges, as behind the logos.
    private(set) var isWhite = false
    @ObservationIgnored private(set) var front: FrontEnd
    /// Set by the host while the window is not in front.
    @ObservationIgnored var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }

            if isPaused { releaseAll() }
            audio.isPaused = isPaused
        }
    }
    @ObservationIgnored var gamepad = GamepadState()
    @ObservationIgnored var soundStyle: SoundStyle {
        didSet { audio.style = soundStyle }
    }

    @ObservationIgnored private let assets: TitleAssets
    @ObservationIgnored private let painter: TitlePainter
    @ObservationIgnored private let audio: TitleAudio
    /// Whether the pictures have more pixels than those of the original.
    @ObservationIgnored var isFine: Bool
    @ObservationIgnored private let onRequest: (TitleRequest) -> Void
    @ObservationIgnored private var held = HeldInputs<InputDevice, PlayerAction>()
    @ObservationIgnored private var reset = ResetButtons()
    /// The movie that is on. Nil while it is being read.
    @ObservationIgnored private var reel: MovieReel?
    @ObservationIgnored private var movieTask: Task<Void, Never>?
    @ObservationIgnored private var displayedFrame: Int?
    /// The options that the host knows.
    @ObservationIgnored private var options: GameOptions
    /// The demo that the host has been asked for.
    @ObservationIgnored private var awaitedDemo: Int?
    /// Whether the host goes on without this session.
    @ObservationIgnored private var isOver = false

    init(
        _ front: FrontEnd, assets: TitleAssets, isFine: Bool, soundStyle: SoundStyle, isMuted: Bool,
        onSoundFailure: @escaping (SoundFailure) -> Void, onRequest: @escaping (TitleRequest) -> Void
    ) {
        self.front = front
        self.assets = assets
        self.isFine = isFine
        self.soundStyle = soundStyle
        self.onRequest = onRequest
        options = front.options
        painter = TitlePainter(assets)
        audio = TitleAudio(
            assets.sounds, style: soundStyle, output: SoundOutput(isMuted: isMuted, onFailure: onSoundFailure))
        audio.levels = SoundLevels(options)
        render()
    }

    deinit { movieTask?.cancel() }

    // MARK: - Input

    func accepts(_ action: PlayerAction) -> Bool {
        switch action {
        case .skip: front.movieFrame != nil
        // This is Start as well, which skips a movie.
        case .menu(.enter): true
        case .menu, .move: front.movieFrame == nil
        default: false
        }
    }

    func input(_ action: PlayerAction, down: Bool, from device: InputDevice) {
        guard !down || accepts(action), held.set(action, down: down, from: device) else { return }

        switch action {
        case .menu(.enter) where down && front.movieFrame != nil: endMovie()
        case .menu(let button): front.menuKey(button, down: down)
        case .skip: if down { endMovie() }
        default: break
        }
    }

    func padPress(_ button: PadButton) { front.padPress(button) }

    func updateSettings(_ pages: [SettingsPage]) { front.updateSettings(pages) }

    /// The host has changed the options itself.
    func updateOptions(_ options: GameOptions) {
        front.updateOptions(options)
        render()
        keepOptions()
    }

    func releaseAll() {
        held.removeAll()
        front.releaseKeys()
    }

    // MARK: - Updates

    /// Called once per display update. A movie waits until it has its next pictures.
    func tick(seconds: Double) {
        guard !isPaused, !isOver else { return }

        if reset.update(gamepad.buttons, seconds: seconds) { front.returnToTitle() }
        if let frame = front.movieFrame, !prepareMovie(at: frame) { return }

        let controls = held.actions.compactMap { action -> Control? in
            if case .move(let control) = action { control } else { nil }
        }
        front.advance(seconds: seconds, controls: Set(controls), stick: PlayerStick(tilt: gamepad.leftStick))
        audio.play(front.sounds)
        render()
        askHost()
    }

    /// The awaited demo has loaded.
    ///
    /// - Returns: Whether it can start. The player may have touched a button by now.
    func startDemo() -> Bool {
        guard !isOver, front.awaitedDemo != nil else { return false }

        front.startDemo()
        isOver = true
        return true
    }

    func skipDemo() {
        front.skipDemo()
        awaitedDemo = nil
    }

    private func askHost() {
        if awaitedDemo != front.awaitedDemo {
            awaitedDemo = front.awaitedDemo
            onRequest(awaitedDemo.map(TitleRequest.prepareDemo) ?? .dropDemo)
        }
        keepOptions()
        for request in front.settingsRequests { onRequest(.change(request)) }
        switch front.outcome {
        case .prepare(let difficulty): onRequest(.prepare(difficulty))
        case .newGame(let difficulty):
            isOver = true
            onRequest(.start(difficulty))
        case .load(let record):
            isOver = true
            onRequest(.load(record))
        case nil: break
        }
    }

    private func keepOptions() {
        guard options != front.options else { return }

        options = front.options
        audio.levels = SoundLevels(options)
        onRequest(.keepOptions(options))
    }

    private func render() {
        presentMovie()
        if blackOpacity != front.blackOpacity { blackOpacity = front.blackOpacity }
        if let next = painter.picture(of: front.page, isFine: isFine) {
            picture = CGImage.make(width: next.width, height: next.height, data: next.rgba)
        }

        let isLogo = if case .boot(let picture) = front.page { picture != .warning } else { false }
        if isWhite != isLogo { isWhite = isLogo }
    }

    // MARK: - Movies

    /// - Returns: Whether the movie can go on.
    private func prepareMovie(at frame: Int) -> Bool {
        guard case .movie(let movie) = front.page else { return true }

        guard let reel else {
            if movieTask == nil { read(movie) }
            return false
        }
        guard !reel.hasFailed, frame < reel.media.frames.count else {
            endMovie()
            return false
        }

        reel.load(from: frame)
        return reel.isReady(at: frame)
    }

    /// A movie that cannot be read counts as seen.
    private func read(_ movie: TitleAssets.Movie) {
        let assets = assets
        movieTask = Task { [weak self] in
            let media = await Task.detached(priority: .userInitiated) { try? assets.movie(movie) }.value
            guard !Task.isCancelled, let self else { return }

            if let media { reel = MovieReel(media) } else { endMovie() }
        }
    }

    private func presentMovie() {
        guard let frame = front.movieFrame else {
            closeMovie()
            return
        }
        guard let reel, let image = reel[frame], frame != displayedFrame else { return }

        if displayedFrame == nil { audio.play(reel.media) }
        movieImage = image
        displayedFrame = frame
    }

    private func endMovie() {
        front.endMovie()
        render()
        askHost()
    }

    private func closeMovie() {
        movieTask?.cancel()
        movieTask = nil
        guard reel != nil else { return }

        reel = nil
        displayedFrame = nil
        movieImage = nil
        audio.stopMovie()
    }
}
