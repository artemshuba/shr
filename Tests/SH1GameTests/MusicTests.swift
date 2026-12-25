import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

// The reference values come from the original C at decompilation revision ae9ba34, built for the
// host: libsd/smf_io.c, smf_mid.c, smf_snd.c and smf_main.c, `Bgm_LayersUpdate`,
// `Map_RoomBgmInit` and `Sd_MidiChannelsVolumeSet`, with a separate model of the sound chip.
// Frames last 1764 samples at 25 Hz. A frame updates the layers before the timer of that sample.

@Test func crashSiteCues() {
    func cue(_ flags: Set<Int>) -> MusicCue {
        var scene = MusicScene(flags: flags, song: 3)
        return CrashSiteMusic().cue(in: &scene)
    }

    #expect(cue([1, 2]).layers == [] && cue([1, 2]).fadeSpeed == 409)
    #expect(cue([1, 3, 4, 8, 13]).layers == [1])
    #expect(cue([3, 20, 21, 22]).layers == [1, 2, 3, 5])
    #expect(cue([3, 23]).layers == [] && cue([3, 23]).fadeSpeed == 1228)
    #expect(cue([3, 20, 23, 24]).layers == [1, 2, 4, 6])
    #expect([[1], [3, 23]].allSatisfy { cue($0).hasSong && cue($0).ignoresRadio })
}

@Test(.needsDisc)
func crashSiteMusicFlags() throws {
    let overlay = try TestDisc.library().file("VIN/MAP0_S00.BIN")
    #expect((0..<8).map { overlay.i16(0x15d04 + 2 * $0) } == [0, 3, 20, 22, 23, 21, 24, 0])
    for (layer, flag) in CrashSiteMusic.layerFlags { #expect(overlay.i16(0x15d04 + 2 * layer) == flag) }
}

@Test func layersFadeLikeTheOriginal() {
    var slow = Playback(), quick = Playback()
    let slowFade = slow.mixes(seconds: 32) { $0 < 20 ? [1, 3] : [1] }
    let quickFade = quick.mixes(seconds: 24) { $0 < 20 ? [1, 3] : [1, 3, 23] }

    #expect(slowFade[0] == nil && slowFade[1]?.sequence == 39)
    #expect([3, 4, 5, 13, 40, 80, 99, 251].map { slowFade[$0]?.sequence } == [39, 38, 37, 29, 10, 23, 29, 29])
    #expect(slowFade[100..<250].allSatisfy { $0 == slowFade[99] })
    let rise = [249: 0, 251: 1, 252: 2, 253: 3, 300: 50, 377: 127, 499: 127]
    for (frame, level) in rise { #expect(slowFade[frame]?.layers[1] == level, "Frame \(frame)") }
    let slowFall = [500: 126, 502: 125, 600: 76, 700: 27, 744: 5, 751: 1, 753: 0]
    for (frame, level) in slowFall { #expect(slowFade[frame]?.layers[1] == level, "Frame \(frame)") }
    let quickFall = [500: 125, 501: 123, 502: 122, 550: 49, 582: 1, 583: 0]
    for (frame, level) in quickFall { #expect(quickFade[frame]?.layers[1] == level, "Frame \(frame)") }
    #expect(slowFade.last??.sequence == 39 && slowFade.last??.layers[2...] == [0, 0, 0, 0, 0, 0])
}

@Test(.needsDisc)
func droneMatchesTheOriginalPlayer() throws {
    let expected = [
        [0, 0], [4_426_707, 5_258_704], [11_853_712, 13_266_217], [27_926_682, 30_418_274],
        [30_431_905, 33_226_393], [36_474_695, 38_806_889],
    ]
    let (sums, first) = try songSums(seconds: 20) { _ in [1, 3] }
    #expect(sums == expected)
    // The key goes down at sample 467466.
    #expect(first == 467_576)
}

// Every layer joins in turn. From second 28 on the song runs out of silent voices and takes
// fading ones for notes that nobody hears.
@Test(.needsDisc)
func allLayersMatchTheOriginalPlayer() throws {
    let expected = [
        [0, 0], [4_426_707, 5_258_704], [11_853_712, 13_266_217], [34_107_238, 36_239_580],
        [60_366_319, 62_687_549], [89_661_772, 93_585_655], [105_744_988, 112_630_397],
        [118_291_714, 121_314_683], [124_951_577, 121_784_116], [143_019_135, 125_327_288],
        [178_419_608, 136_037_703],
    ]
    let starts = [14.0: 20, 18: 21, 22: 22, 24: 23]
    let (sums, _) = try songSums(seconds: 30) { time in
        Set([1, 3] + starts.filter { $0.key <= time }.values)
    }
    #expect(sums == expected)
}

// The same song with 118 effects in 30 seconds, which SdVoKeyOn and SdUtKeyOn of the original started
// from MAP000.VAB and BASE.VAB. SdVoKeyOff stops the ambience as the wheel starts. Steps with and without reverb end and take over voices of the song.
@Test(.needsDisc)
func effectsMatchTheOriginalPlayer() throws {
    let expected = [
        [166_476_750, 169_845_279],
        [155_602_955, 146_263_092],
        [239_830_313, 234_163_519],
        [147_467_390, 145_950_556],
        [121_880_421, 128_026_002],
        [252_358_371, 256_804_307],
        [285_753_400, 290_212_312],
        [369_589_570, 363_180_938],
        [355_045_903, 359_666_138],
        [370_301_744, 361_839_930],
        [364_042_243, 343_876_967],
    ]
    let script = EffectScript(sounds: try #require(try TestDisc.map(.opening).opening).sounds)
    let (sums, _) = try songSums(seconds: 30, flags: EffectScript.flags) { chip, frame in
        script.play(frame, on: &chip)
    }
    #expect(sums == expected)
}

// What PAL SLES-01514 gives to SpuSetKeyOnWithAttr for sounds 1321 and 1322 as the radio of the café comes on.
@Test(.needsDisc)
func radioMatchesTheOriginal() throws {
    let sounds = try #require(try TestDisc.map(.cafe).sounds)
    for (cue, pitch, attackDecay) in [(StorySounds.Cue.radioInterference, 1149, 0xb9ff), (.radioStatic, 1077, 0xa5ff)] {
        let effect = try #require(sounds[cue])
        #expect(MusicVoice.pitch(fine: effect.note * 128 + cue.fine, tone: effect.tone) == pitch)
        #expect(effect.tone.attackDecay == attackDecay && effect.tone.sustainRelease == 0xdfee)
        #expect(effect.sample.loopBlock != nil)
    }
}

// Sd_SfxWithPitchPlay and Note2Pitch at pitches -16, 0, 1 and 15, evaluated apart from SHR.
@Test(.needsDisc)
func effectPitches() throws {
    let sounds = try #require(try TestDisc.map(.opening).opening).sounds
    let concrete = try #require(sounds.steps[.concrete])
    for (fine, pitch) in [(47, 758), (127, 786), (5, 744), (75, 768)] {
        #expect(MusicVoice.pitch(fine: concrete.note * 128 + fine, tone: concrete.tone) == pitch)
    }
    for (cue, pitch) in [(StorySounds.Cue.ambience, 156), (.darkness, 567), (.rain, 787)] {
        let effect = try #require(sounds[cue])
        #expect(MusicVoice.pitch(fine: effect.note * 128, tone: effect.tone) == pitch)
    }
}

@Test func busyChipDropsAnEffect() throws {
    var chip = SoundChip(try .tone(tracks: [[]]))
    let effect = try MapMusic.tone(tracks: [[]]).bank.effect(program: 0, note: 60)
    #expect((0..<24).map { _ in chip.play(effect, left: 127, right: 127) } == Array(0..<24))
    // A voice that has just started is silent, but its key is down.
    #expect(chip.play(effect, left: 127, right: 127) == nil)
}

// A separate floating-point evaluation of the whole formula and all ROOM registers of psx-spx,
// with the stages that `RoomReverb` leaves out.
@Test func roomReverbFollowsTheFormula() {
    let windowLength = 200, burst = 1000..<1100
    let leftSums = [-73756, 0, 0, 8, -65926, 178, 0, 28066, 15544, -707, 82426, -27717, -2699, 3251, 74747, -40431]
    let rightSums = [
        0, 13027, 60729, 0, -56752, 59106, 16804, 25451, -29590, -86275, 45337, 31245, -38904, -4310,
        -2858, -52496,
    ]
    var reverb = RoomReverb(depth: 20)
    let output = (0..<6000).map { index in
        let level = burst.contains(index) ? 16_000 : 0
        return reverb.next(left: level, right: -level)
    }

    // Nothing comes back for 42 milliseconds. The limits allow for one unit of rounding a sample.
    #expect(output[..<2800].allSatisfy { $0 == (0, 0) })
    for (index, expected) in zip(leftSums, rightSums).enumerated() {
        let window = output[(2800 + index * windowLength)...].prefix(windowLength)
        let left = window.reduce(0) { $0 + $1.left }, right = window.reduce(0) { $0 + $1.right }
        #expect(abs(left - expected.0) < windowLength && abs(right - expected.1) < windowLength, "Window \(index)")
    }
}

@Test(arguments: [
    (MusicEvent.Reverb.byTone, false, false), (.byTone, true, true), (.off, true, false), (.on, false, true),
])
func channelsChooseTheReverb(reverb: MusicEvent.Reverb, tone: Bool, isHeard: Bool) throws {
    let part = [
        MusicEvent(wait: 0, action: .reverb(reverb)), MusicEvent(wait: 0, action: .noteOn(note: 60, velocity: 127)),
        MusicEvent(wait: 5, action: .noteOff(note: 60)),
    ]
    var player = SoundChip(try .tone(tracks: [part], hasReverb: tone, reverbDepth: 127))
    player.apply(MusicMix(layers: [0, 0], sequence: 127))
    // The note lasts for less than 1200 samples, and its first echo takes 1840.
    let samples = (0..<6000).map { _ in player.next().left }
    #expect(samples[..<1200].contains { $0 != 0 })
    #expect(samples[1800...].contains { $0 != 0 } == isHeard)
}

@Test func mutedLayerWaitsForItsNextNote() throws {
    // One step for each interrupt. The note sounds for five of every twenty steps.
    let conductor = [
        MusicEvent(wait: 0, action: .tempo(256)), MusicEvent(wait: 0, action: .loopStart),
        MusicEvent(wait: 20, action: .loopEnd),
    ]
    let part = [
        MusicEvent(wait: 0, action: .channel(1)), MusicEvent(wait: 2, action: .noteOn(note: 60, velocity: 127)),
        MusicEvent(wait: 5, action: .noteOff(note: 60)),
    ]
    var player = SoundChip(try .tone(tracks: [conductor, part]))
    let interrupt = Double(7328 * 8) / 768

    func onsets(interrupts: Int) -> [Int] {
        var silence = 1000
        return (0..<Int(Double(interrupts) * interrupt)).filter { _ in
            let isSilent = player.next().left == 0
            defer { silence = isSilent ? silence + 1 : 0 }
            return !isSilent && silence > 100
        }
    }
    player.apply(MusicMix(layers: [0, 0], sequence: 127))
    #expect(onsets(interrupts: 25).isEmpty)

    // The layer comes in during a note, which stays silent.
    player.apply(MusicMix(layers: [0, 127], sequence: 127))
    let heard = onsets(interrupts: 80)
    #expect(heard.count == 4 && heard[0] > Int(10 * interrupt))
    for (earlier, later) in zip(heard, heard.dropFirst()) {
        #expect(abs(Double(later - earlier) - 20 * interrupt) < 2)
    }

    player.apply(MusicMix(layers: [0, 127], sequence: 0))
    _ = onsets(interrupts: 12)
    #expect(onsets(interrupts: 80).isEmpty)
}

/// Two maps with one song: the notes go on, the effects do not. Another song starts from its beginning.
@Test func songPlaysOnInTheNextMap() throws {
    let part = [
        MusicEvent(wait: 0, action: .tempo(256)), MusicEvent(wait: 0, action: .noteOn(note: 60, velocity: 127)),
        MusicEvent(wait: 5, action: .noteOff(note: 60)),
    ]
    let song = try MapMusic.tone(tracks: [part], number: 7), other = try MapMusic.tone(tracks: [part], number: 8)
    let mix = MusicMix(layers: [0, 0], sequence: 127)
    var chip = SoundChip([song])
    #expect(chip.continued(with: [song], mix: mix) == nil)

    chip.apply(mix)
    for _ in 0..<1000 { _ = chip.next() }
    #expect(chip.continued(with: [other], mix: mix) == nil && chip.continued(with: [song], mix: nil) == nil)

    var second = mix
    second.song = 1
    var next = try #require(chip.continued(with: [other, song], mix: second))
    next.apply(second)
    for _ in 0..<2000 {
        let (old, new) = (chip.next(), next.next())
        #expect(old == new)
    }
}

/// Both floors of the other school have one song. It does not begin again on the stairs between them.
@Test(.needsDisc)
func musicComesAlongWithHarry() throws {
    let first = try TestDisc.map(#require(Location(code: "1_02")))
    let second = try TestDisc.map(#require(Location(code: "1_03")))
    #expect(first.songs[0].number == second.songs[0].number)

    let assets = try TestDisc.combatAssets()
    var world = World(map: first, combatAssets: assets, isPractice: false)
    for _ in 0..<600 { world.advance(seconds: 1 / 60, controls: [], running: false) }
    // Taken out of the world first: a failed check describes everything that it reads from.
    let music = world.storyMusic
    let mix = try #require(music?.mix)
    #expect(mix.layers.contains { $0 != 0 })

    var save = world.saveStory(at: .zero, facing: 0)
    save.music = music
    var next = World(map: second, combatAssets: assets, isPractice: false, arrival: save)
    let begun = next.musicMix
    #expect(begun == mix)

    // A second start begins the song over.
    next.restart(from: next.arrival)
    let restarted = next.musicMix
    #expect(restarted == nil)
}

@Test(.needsDisc)
func droneStartsAfterTheMovie() throws {
    var walk = AlleyWalk(World(map: try TestDisc.map(.opening)))
    #expect(walk.world.musicMix == nil)
    walk.wait(120)
    #expect(walk.world.musicMix?.layers[1] == 0)

    walk.world.finishForExploration()
    walk.face([-4, -140])
    // A skip of the approach would take the movie with it.
    for _ in 0..<6000 where walk.world.movieFrame == nil {
        walk.world.advance(seconds: 1 / 120, controls: [.forward], running: false)
    }
    try #require(walk.world.movieFrame != nil && !walk.world.events.flags.contains(3))
    let held = try #require(walk.world.musicMix)
    #expect(held.layers[1] == 0)
    walk.wait(600)
    #expect(walk.world.movieFrame != nil && walk.world.musicMix == held)

    walk.world.skipCutscene()
    try #require(walk.world.events.flags.contains(3))
    // Half of the fade of five seconds, then the rest. Cutscenes do not hold it.
    walk.wait(300)
    #expect((55...70).contains(try #require(walk.world.musicMix).layers[1]))
    walk.wait(320)
    #expect(walk.world.musicMix == MusicMix(layers: [0, 127, 0, 0, 0, 0, 0, 0], sequence: 39))

    walk.world.reset()
    #expect(walk.world.musicMix == nil)
}

/// Sums of the absolute samples in every two seconds from the eighth, and the first sample with sound.
private func songSums(
    seconds: Int, flags: (Double) -> Set<Int>, effects: (inout SoundChip, Int) -> Void = { _, _ in }
) throws -> (sums: [[Int]], first: Int?) {
    let music = try #require(try TestDisc.map(.opening).songs.first)
    var player = SoundChip(music), playback = Playback()
    var sums = [[Int]](), first: Int?

    for frame in 0..<seconds * Playback.frameRate {
        if frame >= 8 * Playback.frameRate && frame.isMultiple(of: 2 * Playback.frameRate) { sums.append([0, 0]) }
        if let mix = playback.next(flags: flags) { player.apply(mix) }
        effects(&player, frame)
        for index in 0..<Playback.frameLength {
            let sample = player.next()
            if first == nil && (sample.left != 0 || sample.right != 0) { first = frame * Playback.frameLength + index }
            guard !sums.isEmpty else { continue }

            sums[sums.count - 1][0] += abs(sample.left)
            sums[sums.count - 1][1] += abs(sample.right)
        }
    }
    return (sums, first)
}

/// The frames of the reference run: the movie holds them from the fourth to the tenth second.
private struct Playback {
    static let frameRate = 25
    static let frameLength = 1764
    private static let movie = 4 * frameRate..<10 * frameRate

    private var layers = MusicLayers()
    private var clock = EventClock(hz: frameRate)
    private var frame = 0

    /// `flags` receives the time in seconds. Flag 3 waits for the end of the movie.
    mutating func next(flags: (Double) -> Set<Int>) -> MusicMix? {
        defer { frame += 1 }
        let raw = clock.tick()
        guard !Self.movie.contains(frame) else { return layers.mix }

        let set = flags(Double(frame) / Double(Self.frameRate))
        var scene = MusicScene(flags: frame < Self.movie.lowerBound ? [1] : set, song: 3)
        scene.raw = raw
        layers.update(CrashSiteMusic().cue(in: &scene), in: scene)
        return layers.mix
    }

    mutating func mixes(seconds: Int, flags: (Double) -> Set<Int>) -> [MusicMix?] {
        (0..<seconds * Self.frameRate).map { _ in next(flags: flags) }
    }
}

/// The effects of the reference run.
private struct EffectScript {
    let sounds: StorySounds

    init(sounds: StorySounds) {
        self.sounds = sounds
    }

    static func flags(at time: Double) -> Set<Int> {
        let starts = [14.0: 20, 18: 21, 22: 22, 24: 23, 30: 24]
        return Set([1, 3] + starts.filter { $0.key <= time }.values)
    }

    func play(_ frame: Int, on chip: inout SoundChip) {
        let single: [Int: (StorySounds.Cue, Int, Int)] = [
            0: (.ambience, 47, 47), 300: (.alley, 107, 107), 350: (.lockedDoor, 60, 30), 400: (.lighter, 50, 70),
            450: (.darkness, 40, 40), 550: (.darkness, 50, 50),
        ]
        if let (cue, left, right) = single[frame], let effect = sounds[cue] {
            chip.play(effect, id: cue.rawValue, left: left, right: right)
        }
        if frame == 600, let effect = sounds[.wheel] {
            chip.release(StorySounds.Cue.ambience.rawValue)
            chip.play(effect, id: StorySounds.Cue.wheel.rawValue, left: 127, right: 127)
        }
        if frame >= 600 {
            let level = 20 + (frame - 600) % 12
            chip.update(StorySounds.Cue.wheel.rawValue, left: level, right: level / 2)
        }
        if frame == 500, let effect = sounds[.rain] {
            chip.play(effect, id: StorySounds.Cue.rain.rawValue, left: 127, right: 127)
        } else if frame > 500 {
            let level = min(72, (frame - 500) / 4)
            chip.update(StorySounds.Cue.rain.rawValue, left: level, right: level * 3 / 4)
        }
        if frame >= 250 { step(frame, on: &chip) }
    }

    private func step(_ frame: Int, on chip: inout SoundChip) {
        if frame.isMultiple(of: 10), let effect = sounds.steps[.concrete] {
            chip.play(effect, left: 20 + frame % 60, right: 90 - frame % 60, fine: frame * 37 % 128)
        }
        if frame % 25 == 5, let effect = sounds.steps[.grass] { chip.play(effect, left: 60, right: 60) }
        if frame % 25 == 9, let effect = sounds.steps[.floor8] {
            chip.play(effect, left: 60, right: 60, fine: 127)
        }
        if frame % 25 == 13, let effect = sounds[.footstep] { chip.play(effect, left: 70, right: 50) }
    }
}

private extension MapMusic {
    /// One program with a constant tone. Channel 1 belongs to layer 1.
    static func tone(
        tracks: [[MusicEvent]], number: Int = 0, hasReverb: Bool = false, reverbDepth: Int = 0
    ) throws -> MapMusic {
        // Both envelope registers rise and fall at their fastest.
        let tone = SoundTone(
            notes: 0...127, center: 60, shift: 0, volume: 127, pan: 64, hasReverb: hasReverb, bendDown: 0, bendUp: 0,
            attackDecay: 0x000f, sustainRelease: 0, sample: 0)
        let block: [UInt8] = [0, 7] + [UInt8](repeating: 0x11, count: 14)
        let bank = SoundBank(
            volume: 127, pan: 64, programs: [SoundProgram(volume: 127, pan: 64, tones: [tone])],
            samples: [try VoiceSample(Data(block))])
        let layers = (0..<channelCount).map { $0 == 1 ? 1 : 0 }
        return try MapMusic(
            number: number, score: MusicScore(tracks: tracks), bank: bank, channelLayers: layers,
            reverbDepth: reverbDepth)
    }
}
