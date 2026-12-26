import CoreGraphics
import SH1Assets

/// The pictures of a long movie, of which only the next few are in memory.
@MainActor
final class MovieReel {
    /// Pictures that wait for their turn, one second of them.
    private static let store = StoryMedia.fps

    let media: StoryMedia
    /// Whether a picture could not be decoded.
    private(set) var hasFailed = false
    private var pictures = [Int: CGImage]()
    private var tasks = [Int: Task<Void, Never>]()

    init(_ media: StoryMedia) {
        self.media = media
        load(from: 0)
    }

    deinit { for task in tasks.values { task.cancel() } }

    subscript(frame: Int) -> CGImage? { pictures[frame] }

    /// Whether the movie can go on. It starts with a full store, so that its sound never has to wait.
    func isReady(at frame: Int) -> Bool {
        let last = min(frame == 0 ? Self.store : frame, media.frames.count) - (frame == 0 ? 1 : 0)
        return (frame...max(frame, last)).allSatisfy { pictures[$0] != nil }
    }

    /// Decodes what comes next, and lets go of what is over.
    func load(from frame: Int) {
        for old in pictures.keys where old < frame { pictures[old] = nil }
        for old in tasks.keys where old < frame { tasks.removeValue(forKey: old)?.cancel() }

        for index in frame..<min(frame + Self.store, media.frames.count)
        where pictures[index] == nil && tasks[index] == nil {
            let data = media.frames[index]
            tasks[index] = Task { [weak self] in
                let picture = await Task.detached(priority: .userInitiated) {
                    try? MoviePictures.image(of: data)
                }.value
                guard !Task.isCancelled, let self else { return }

                tasks[index] = nil
                pictures[index] = picture
                if picture == nil { hasFailed = true }
            }
        }
    }
}
