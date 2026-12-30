import Foundation
import SH1Assets
import SHCore
import simd

/// A periodic low-pass fit for small movements around a resting pose.
/// Work on joint-local deltas so constant bind offsets stay exact. Sampling
/// the fit directly keeps velocity continuous at keys and the loop seam.
struct RestLoop: Sendable {
    private let frames: ClosedRange<Int>
    private let mean: [Transform]
    private let harmonics: [(cosine: [Transform], sine: [Transform])]

    init(model: CharacterModel, frames: ClosedRange<Int>, harmonics count: Int) {
        self.frames = frames
        let n = Float(frames.count)
        let first = model.joints(at: frames.lowerBound)
        let deltas = frames.map { frame in
            zip(model.joints(at: frame), first).map {
                Transform(basis: $0.basis - $1.basis, offset: $0.offset - $1.offset)
            }
        }
        func sum(_ initial: [Transform], weight: (Float) -> Float) -> [Transform] {
            var result = initial
            for (i, key) in deltas.enumerated() {
                let w = weight(2 * .pi * Float(i) / n)
                for j in key.indices { result[j].add(key[j], weight: w) }
            }
            return result
        }

        mean = sum(first) { _ in 1 / n }
        let blank = Array(repeating: Transform(basis: matrix_identity_float3x3 * 0), count: first.count)
        harmonics = (1...count).map { k in
            (
                sum(blank) { 2 / n * cos(Float(k) * $0) },
                sum(blank) { 2 / n * sin(Float(k) * $0) }
            )
        }
    }

    func contains(_ sample: PoseSample) -> Bool { frames.contains(sample.frame) && frames.contains(sample.next) }

    /// The joints of a sample, each in the space of its parent, or `nil` outside the loop.
    func joints(at sample: PoseSample) -> [Transform]? {
        guard contains(sample) else { return nil }

        let from = sample.frame - frames.lowerBound
        let to =
            sample.frame == frames.upperBound && sample.next == frames.lowerBound
            ? frames.count : sample.next - frames.lowerBound
        let phase = Float(from) + Float(to - from) * sample.fraction
        let angle = 2 * Float.pi * phase / Float(frames.count)

        var pose = mean
        for (i, pair) in harmonics.enumerated() {
            let t = Float(i + 1) * angle
            let c = cos(t), s = sin(t)
            for j in pose.indices {
                pose[j].add(pair.cosine[j], weight: c)
                pose[j].add(pair.sine[j], weight: s)
            }
        }
        return pose
    }
}

private extension Transform {
    mutating func add(_ value: Transform, weight: Float) {
        basis += value.basis * weight
        offset += value.offset * weight
    }
}
