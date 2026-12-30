import AtomicBase
import Foundation
import Synchronization

/// A texture of a mod that is made when something first shows it. A mod that stays off costs no time and no memory.
public final class DeferredTexture: Sendable {
    /// The outer `nil` stands for one that nobody has asked for.
    private let made = Mutex<TextureReference??>(nil)
    private let make: @Sendable () -> TextureReference?

    /// `nil` if the picture cannot be read any more.
    public var reference: TextureReference? {
        made.withLock { made in
            if let made { return made }

            let reference = make()
            made = .some(reference)
            return reference
        }
    }

    public init(_ make: @escaping @Sendable () -> TextureReference?) { self.make = make }

    /// Makes several at once, on all cores.
    public static func load(_ textures: [DeferredTexture]) {
        let each = Array(Dictionary(textures.map { (ObjectIdentifier($0), $0) }) { first, _ in first }.values)
        DispatchQueue.concurrentPerform(iterations: each.count) { _ = each[$0].reference }
    }
}
