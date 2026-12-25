import SH1Game
import Testing
import simd
@testable import SH1Rendering

private let frame = 1.0 / 60

/// They depend on nothing but the time, so a pause holds them and the same moment always looks the same.
@Test func pitEmbersFollowTheTime() {
    let one = PitEmber.shown(at: 12.5), same = PitEmber.shown(at: 12.5), next = PitEmber.shown(at: 12.5 + frame)
    #expect(one.map(\.position) == same.map(\.position))
    #expect(one.map(\.position) != next.map(\.position))
}

/// Also after hours of play there are always about as many, and none of them is out of place.
@Test func pitEmbersKeepBurning() {
    for time in stride(from: 0, to: 20_000, by: 97.3) {
        let embers = PitEmber.shown(at: time)
        #expect((PitEmber.count * 4 / 5...PitEmber.count).contains(embers.count))
        for ember in embers {
            #expect((0...8).contains(ember.position.y) && simd_length(ember.position * [1, 0, 1]) < 4)
            #expect((0...1).contains(ember.heat) && ember.size > 0)
            // In a frame they fly on without a jump.
            #expect(simd_length(ember.position - ember.tail) < 0.2)
        }
    }
}

/// The sprites of the disc fly straight up. These swing to the side, some fall back, and all of them cool down.
@Test func pitEmbersSwirlAndCoolDown() {
    var sideways = 0, falling = 0, count = 0
    var high: [Float] = [], low: [Float] = []
    for time in stride(from: 100.0, to: 130, by: 0.5) {
        for ember in PitEmber.shown(at: time) {
            let way = ember.position - ember.tail
            count += 1
            if simd_length(way * [1, 0, 1]) > 0.3 * abs(way.y) { sideways += 1 }
            if way.y < 0 { falling += 1 }
            if ember.position.y > 3.5 {
                high.append(ember.heat)
            } else if ember.position.y < 1.5 {
                low.append(ember.heat)
            }
        }
    }
    #expect(sideways > count / 4)
    #expect(falling > count / 50 && falling < count / 4)
    #expect(high.count > 50 && low.count > 50)
    #expect(high.reduce(0, +) / Float(high.count) < 0.7 * low.reduce(0, +) / Float(low.count))
}
