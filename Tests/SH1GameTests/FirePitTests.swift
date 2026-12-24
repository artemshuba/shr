import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Game

// Map_WorldObjectsInit, Map_WorldObjectsUpdate, func_8005E89C and the particle functions of MAP1_S05 at ae9ba34 (EUR),
// compiled from C. The generator starts with 1514 and serves nothing else.

/// Every flame and spark in the order of the particle buffer, in pictures of 163 units: place, color and picture.
@Test func pitFireMatchesPackets() {
    let expected: [Int: (count: Int, sum: UInt32)] = [
        1: (256, 0xc578f955), 40: (292, 0x06e2f244), 80: (294, 0x03d0a4c8), 120: (297, 0xfc7b6b3a),
        200: (293, 0x59f7c8ce), 400: (291, 0xd0bbcd18),
    ]
    var fire = PitFire(), check = Checksum()
    for picture in 1...400 {
        let shown = fire.shown(around: .zero)
        for particle in shown {
            let place = particle.position * 4096
            for value in [place.x, -place.y, -place.z] { check.mix(Int(value)) }
            for value in [particle.tint.x, particle.tint.y, particle.tint.z] { check.mix(value) }
            switch particle.shape {
            case .flame(let index): check.mix(index)
            case .spark: check.mix(3)
            }
        }
        if let row = expected[picture] { #expect(shown.count == row.count && check.value == row.sum, "\(picture)") }
        fire.update(raw: PitFire.picture)
    }
}

/// Shorter steps leave the fire as dense, as high and as wide as the game shows it.
@Test func pitFireKeepsItsShape() {
    func shape(steps: [Int]) -> [Float] {
        var fire = PitFire(), sums = SIMD4<Float>.zero
        let seconds = 40 * 4096
        var elapsed = 0, index = 0, looks = 0
        while elapsed < seconds {
            let raw = steps[index % steps.count]
            index += 1
            elapsed += raw
            fire.update(raw: raw)
            let shown = fire.shown(around: .zero)
            let flames = shown.filter { $0.shape != .spark }
            let height = flames.reduce(0) { $0 + $1.position.y } / Float(flames.count)
            let width = flames.reduce(0) { $0 + simd_length(SIMD2($1.position.x, $1.position.z)) } / Float(flames.count)
            sums += [Float(flames.count), Float(shown.count - flames.count), height, width]
            looks += 1
        }
        return (0..<4).map { sums[$0] / Float(looks) }
    }

    let original = shape(steps: [PitFire.picture]), quick = shape(steps: [34, 34, 34, 34, 34, 34, 35])
    for (value, reference, tolerance) in zip3(quick, original, [3, 2, 0.05, 0.03]) {
        #expect(abs(value - reference) < tolerance, "\(quick) \(original)")
    }
}

private func zip3(_ a: [Float], _ b: [Float], _ c: [Float]) -> [(Float, Float, Float)] {
    zip(a, zip(b, c)).map { ($0, $1.0, $1.1) }
}

/// `g_SysWork.lightIntensity` with event flag 129, in pictures and at 120 Hz.
@Test func lampFlickerMatchesOriginal() {
    let rows: [(delta: Int, count: Int, samples: [Int], sum: UInt32)] = [
        (163, 400, [5643, 5628, 5603, 5890, 5068, 5951, 5310, 5879], 0xbff7553f),
        (34, 2000, [5553, 5651, 5894, 5990, 5159, 5584, 5988, 5633], 0xb8ce532b),
    ]
    for row in rows {
        var flicker = LampFlicker(), check = Checksum(), samples = [Int]()
        for update in 0..<row.count {
            flicker.advance(row.delta)
            check.mix(flicker.intensity)
            if update.isMultiple(of: row.count / 16) { samples.append(flicker.intensity) }
        }
        #expect(Array(samples.prefix(8)) == row.samples && check.value == row.sum)
    }
}

/// Q12_MULT_PRECISE rounds the turn of a picture down: 6 and -41 units.
@Test func pitWheelsTurn() {
    var pit = FirePit()
    #expect(pit.wheelYaw == 0 && pit.sphereYaw == 0)
    for _ in 0..<50 { pit.update(raw: PitFire.picture) }
    #expect(abs(pit.wheelYaw - 300 * .pi / 2048) < 1e-5)
    #expect(abs(pit.sphereYaw + 2050 * .pi / 2048) < 1e-5)
}

/// Sound 1478 at Q8(0.5), 1.5 m over the pit and silent from 16 m on.
@Test func pitSoundFallsOff() {
    let camera = CameraPose(position: [19.7, 1.5, 19.1], yaw: 0, pitch: 0)
    let near = FirePit.mix(player: [19.7, 1.5, 19.1], camera: camera)
    let half = FirePit.mix(player: [19.7, 1.5, 27.1], camera: camera)
    let far = FirePit.mix(player: [19.7, 1.5, 35.2], camera: camera)
    #expect(near.volume == 128 && half.volume == 64 && !far.isAudible, "\(near) \(half) \(far)")
}
