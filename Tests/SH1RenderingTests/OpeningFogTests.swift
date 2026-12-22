import Foundation
import SH1Assets
import Testing
@testable import SH1Rendering

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func openingSubtitleBitmaps() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let library = try Library(url: URL(fileURLWithPath: path))
    let track = try #require(library.map(.opening).opening)
    let frames = try track.messages.map { message in
        try #require(SubtitleBitmap(message.text, font: track.subtitleFont))
    }
    #expect(SubtitleBitmap(track.redirectText, font: track.subtitleFont) != nil)
    #expect(frames.prefix(6).map(\.width) == [191, 77, 168, 149, 60, 89])
    #expect(frames.map(\.height) == [16, 16, 16, 32, 16, 16, 32, 16, 16])
    for frame in frames {
        let alpha = stride(from: 3, to: frame.rgba.count, by: 4).map { frame.rgba[$0] }
        #expect(alpha.contains(0) && alpha.contains(255))
    }
}

@Test func openingFogRamp() {
    let ramp = OpeningFog.ramp
    #expect(ramp.count == 128)
    #expect(ramp == ramp.sorted())
    #expect([0,8,16,24,32,48,64,80,96,108,110,111,127].map { ramp[$0] }
            == [0,5,49,84,105,151,194,225,244,253,254,255,255])
    let sky = (OpeningFog.background * Float(255)).rounded(.toNearestOrAwayFromZero)
    #expect(sky == SIMD3<Float>(107,99,115))
}

#if canImport(AVFAudio)
import AVFAudio

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func openingFootstepAudio() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.opening)
    let track = try #require(map.opening)
    let media = try #require(map.media)
    let gate = try AVAudioPlayer(data: track.alley.wave)
    #expect(gate.duration > 0 && gate.numberOfChannels == 1)
    #expect(track.alley.samples.contains { $0 != 0 })
    for (wave, sectors) in zip(media.voices, [55,28,27]) {
        let voice = try AVAudioPlayer(data: wave)
        #expect(voice.numberOfChannels == 2)
        #expect(abs(voice.duration - Double(sectors * 2016) / 37800) < 0.001)
    }
    let loop = track.ambience
    #expect(loop.samples.count == (992 - 3) * 28)
    #expect(loop.sampleRate == 1680)
    let ambience = try AVAudioPlayer(data: loop.wave)
    #expect(abs(ambience.duration - 989 * 28 / 1680.0) < 0.001)
    // BASE.VAB tone 7 uses sample 5 with an end flag on block 54.
    // Sd_SfxWithPitchPlay and PitchTbl (EUR ae9ba34f), rounded Hz.
    let concrete = track.concrete
    #expect(concrete.samples.count == 55 * 28)
    #expect(concrete.samples.contains { $0 > 1000 })
    for (pitch, hz) in [(-16, 8161), (0, 8463), (1, 8010), (15, 8269)] {
        let voice = try AVAudioPlayer(data: concrete.concreteWave(pitch: pitch))
        #expect(abs(voice.duration - 1540.0 / Double(hz)) < 0.001)
    }
    let clip = track.footstep
    #expect(clip.samples.count == 92 * 28)
    #expect(clip.samples.contains { $0 > 1000 })
    let player = try AVAudioPlayer(data: clip.wave)
    #expect(player.numberOfChannels == 1)
    #expect(abs(player.duration - Double(clip.samples.count) / Double(clip.sampleRate)) < 0.001)
}
#endif
