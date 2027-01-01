import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SH1Rendering

@Test(.needsDisc)
func openingSubtitleBitmaps() throws {
    let track = try #require(TestDisc.map(.opening).opening)
    let frames = try track.messages.map { message in
        try #require(SubtitleBitmap(message.text, font: track.subtitleFont))
    }
    #expect(SubtitleBitmap(track.redirectText, font: track.subtitleFont) != nil)
    // A page that is still being typed keeps its size.
    let whole = try #require(SubtitleBitmap(track.redirectText, font: track.subtitleFont))
    let part = try #require(SubtitleBitmap(track.redirectText, font: track.subtitleFont, length: 1))
    #expect(part.width == whole.width && part.height == whole.height && part.rgba != whole.rgba)
    #expect(part.rgba.contains { $0 != 0 })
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
    #expect(
        [0, 8, 16, 24, 32, 48, 64, 80, 96, 108, 110, 111, 127].map { ramp[$0] }
            == [0, 5, 49, 84, 105, 151, 194, 225, 244, 253, 254, 255, 255])
    let sky = (OpeningFog.background * Float(255)).rounded(.toNearestOrAwayFromZero)
    #expect(sky == SIMD3<Float>(107, 99, 115))
}

#if canImport(AVFAudio)
    import AVFAudio

    @Test(.needsDisc)
    func openingVoiceClips() throws {
        let media = try #require(try TestDisc.map(.opening).media)
        for (wave, sectors) in zip(media.voices, [55, 28, 27]) {
            let voice = try AVAudioPlayer(data: wave)
            #expect(voice.numberOfChannels == 2)
            #expect(abs(voice.duration - Double(sectors * 2016) / 37800) < 0.001)
        }
    }
#endif

#if canImport(Metal)
    import Metal
    import SH1Game

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatParticleFrame() async throws {
        let resources = try TestDisc.combatAssets()
        var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
        let stage = try Stage { _ in }
        stage.install(world)
        try #require(stage.hasCombatPalette == true)
        world.combatKey(.attack, down: true)
        for _ in 0..<140 {
            world.advance(seconds: 1.0 / 120, controls: [], running: false)
            if world.combat?.effects.flash != nil { break }
        }
        let flash = try #require(world.combat?.effects.flash)
        var pose = world.camera
        // Keep the muzzle in the viewport regardless of road camera changes.
        pose.position = flash.muzzle + [0.8, 0, 0]
        pose.yaw = -.pi / 2
        pose.pitch = 0
        stage.render(
            camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let map = try #require(stage.output.scene.root.children.first { $0.name == world.map.location.title })
        let effects = try #require(map.children.first { $0.name == "Weapon and contact particles" })
        func image(_ visible: Bool) async throws -> [UInt8] {
            effects.isVisible = visible
            let shot = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
            return try #require(shot).rgba8Pixels
        }
        let active = try await image(true)
        let base = try await image(false)
        let repeatFrame = try await image(true)
        let samples = stride(from: 0, to: base.count, by: 4)
        let brighter = samples.filter { Int(active[$0]) > Int(base[$0]) + 16 }.count
        #expect(brighter > 10)
        #expect(active.elementsEqual(repeatFrame))
    }

    // ae9ba34 EUR env_effects.c 1339–1379, 1747–1784, 2438–2469,
    // 2548–2588. PAL BLD.TIM at (240,144), (240,176), (208,9) and (16,16)
    // contains indices 1/0/0/0. RGB555 in CLUT 3/4/0/0 is (22,22,18),
    // (11,11,11), (2,12,12) and (2,12,12). CLUT 2 is (16,16,16).
    // Expected colours use the GPU's floor(texel * shade / 128), saturating
    // separately in ordering-table order. Unmasked destinations, no dither.
    // func_80055A90 at camera Z = 4 m gives a veil of (5,5,6), preset 1.
    // Exact 5-bit display RGB after the sRGB render-target round trip.
    @Test(.needsDisc, .needsMetal)
    @MainActor func combatPaletteReadback() throws {
        let atlas = try TestDisc.combatAssets().effects
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        let source = """
            #include <metal_stdlib>
            using namespace metal;
            \(CombatPalette.kernel)

            vertex float4 test_vertex(uint i [[vertex_id]]) {
                return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1);
            }
            fragment float4 test_fragment(float4 in [[position]], float4 base [[color(0)]],
                                          texture2d<float> atlas [[texture(0)]]) {
                // The extra four samples address CLUT 6 directly. The last
                // two are the same type 3 texel through CLUTs 6 and 0.
                uint2 coords[] = { uint2(1008,144), uint2(240,432), uint2(208,9), uint2(16,16),
                                   uint2(720,265), uint2(528,272), uint2(752,272), uint2(240,16) };
                int intensity[] = {48,48,249,128,249,128,160,160};
                int kinds[] = {0,1,2,3,2,3,3,3};
                int which = (int(in.x) & 3) + ((int(in.x) & 8) >> 1);
                // The second row is the night, with the tint of preset 3.
                if (in.y > 1) {
                    return float4(combat_night(atlas, coords[which], kinds[which], intensity[which],
                                               int3(121,128,138), 3, base.rgb), 1);
                }
                float3 rgb = combat_composite(atlas, coords[which], kinds[which], intensity[which], 4.0f,
                                              (int(in.x) & 4) != 0, base.rgb);
                return float4(rgb,1);
            }
            """
        let library = try device.makeLibrary(source: source, options: nil)
        let pipeline = MTLRenderPipelineDescriptor()
        pipeline.vertexFunction = library.makeFunction(name: "test_vertex")
        pipeline.fragmentFunction = library.makeFunction(name: "test_fragment")
        pipeline.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb
        let state = try device.makeRenderPipelineState(descriptor: pipeline)
        let input = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: atlas.atlasWidth,
            height: atlas.atlasHeight, mipmapped: false)
        input.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: input))
        try atlas.unpacked().withUnsafeBytes { bytes in
            let address = try #require(bytes.baseAddress)
            texture.replace(
                region: MTLRegionMake2D(0, 0, input.width, input.height), mipmapLevel: 0,
                withBytes: address, bytesPerRow: input.width * 4)
        }
        let output = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: 16,
            height: 2, mipmapped: false)
        output.usage = .renderTarget
        output.storageMode = .shared
        let target = try #require(device.makeTexture(descriptor: output))
        func read(_ r: Double, _ g: Double, _ b: Double, row: Int = 0) throws -> [[Int]] {
            func linear(_ x: Double) -> Double { pow((x / 31 + 0.055) / 1.055, 2.4) }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColorMake(linear(r), linear(g), linear(b), 1)
            pass.colorAttachments[0].storeAction = .store
            let buffer = try #require(queue.makeCommandBuffer())
            let encoder = try #require(buffer.makeRenderCommandEncoder(descriptor: pass))
            encoder.setRenderPipelineState(state)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
            try #require(buffer.status == .completed)
            var bytes = [UInt8](repeating: 0, count: 64)
            target.getBytes(&bytes, bytesPerRow: 64, from: MTLRegionMake2D(0, row, 16, 1), mipmapLevel: 0)
            return stride(from: 0, to: 64, by: 4).map { offset in
                bytes[offset..<(offset + 3)].map { (Int($0) * 31 + 127) / 255 }
            }
        }
        let dark = try read(3, 6, 9)
        let bright = try read(24, 27, 30)
        #expect(
            Array(dark.prefix(8)) == [
                [11, 14, 11], [6, 10, 13], [0, 0, 0], [2, 0, 0], [11, 14, 11], [10, 13, 17], [6, 5, 6], [5, 5, 6],
            ])
        #expect(
            Array(bright.prefix(8)) == [
                [31, 31, 31], [27, 31, 31], [21, 4, 7], [23, 15, 18], [31, 31, 31], [31, 31, 31], [27, 18, 17],
                [23, 20, 23],
            ])
        // CLUT 6 index zero is (8,8,31). With subtractive tpage 0x4b
        // this removes more blue than red or green, even on a bright floor.
        #expect(
            Array(dark.suffix(8)) == [
                [0, 0, 0], [0, 0, 0], [0, 0, 0], [1, 0, 0], [5, 5, 6], [5, 5, 6], [5, 5, 6], [5, 5, 6],
            ])
        #expect(
            Array(bright.suffix(8)) == [
                [10, 12, 0], [17, 19, 0], [15, 17, 0], [22, 12, 14],
                [21, 22, 6], [20, 23, 11], [19, 22, 6], [23, 19, 21],
            ])
        // Without a veil: the flash in (96,96,64), the smoke in the tint, and blood and stain in plain grey, which stop
        // at the brightness screen.
        #expect(try read(3, 6, 9, row: 1).prefix(4) == [[19, 22, 18], [6, 10, 13], [3, 3, 3], [3, 3, 3]])
        #expect(try read(24, 27, 30, row: 1).prefix(4) == [[31, 31, 31], [27, 31, 31], [21, 4, 7], [22, 15, 18]])
    }
#endif

#if canImport(Metal)
    import simd

    // PAL BG_ETC.TIM page 12. The line uses nibble 11 with eight embedded
    // CLUTs at (768,104...111). The end cap indexes (768,96) separately.
    // ae9ba34 EUR Particle_HyperBlasterBeamDraw, regular map variant.
    @Test(.needsDisc, .needsMetal)
    @MainActor func combatBeamFrame() async throws {
        let resources = try TestDisc.combatAssets()
        let atlas = resources.beamAtlas.rgba
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let start = (16 * y + x) * 4
            return Array(atlas[start..<start + 4])
        }
        #expect(pixel(3, 0) == [0, 0, 0, 0] && pixel(3, 1) == [222, 222, 222, 255])
        for (row, value) in [6, 5, 5, 4, 4, 3, 2, 2].enumerated() {
            let byte = UInt8(value * 255 / 31)
            for column in 10...13 {
                #expect(pixel(column, row) == [byte, byte, UInt8((value + 2) * 255 / 31), 255])
            }
        }

        var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
        let stage = try Stage { _ in }
        stage.install(world)
        try #require(stage.hasCombatPalette == true)
        let map = try #require(stage.output.scene.root.children.first { $0.name == world.map.location.title })
        let sight = try #require(map.children.first { $0.name == "Hyper Blaster sight" })
        func image(_ visible: Bool) async throws -> [UInt8] {
            sight.isVisible = visible
            let shot = await stage.output.renderImage(size: CGSize(width: 640, height: 360), shaderTime: 0)
            return try #require(shot).rgba8Pixels
        }
        for color in BlasterColor.allCases {
            var rules = try #require(world.combat?.status.rules)
            rules.blasterColor = color
            world.reset(combatRules: rules)
            world.combatKey(.select(.blaster), down: true)
            world.combatKey(.aim, down: true)
            for _ in 0..<62 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            let beam = try #require(world.combat?.effects.beam)
            let a = beam.point(0), b = beam.point(1)
            let side = simd_normalize(SIMD3<Float>(a.z - b.z, 0, b.x - a.x))
            var pose = world.camera
            pose.yaw = atan2(-side.x, side.z)
            pose.pitch = 0
            for distance: Float in [0.01, 0.5, 1.25, 4.125, 7.875, 8.0] {
                let vertices = BeamMesh.vertices(
                    beam, view: CameraView(CameraPose(position: side * distance, yaw: pose.yaw, pitch: 0)),
                    origin: a, fov: world.defaultFOV)
                if distance < 1 / 32 || distance >= 255 / 32 {
                    #expect(vertices.isEmpty)
                    continue
                }
                try #require(vertices.count == beam.count * 6 + 3)
                let line = try #require(vertices.first { $0.uv.x > 0.5 })
                #expect(line.uv.y * 8 == Float(Int(distance)) + 0.5)
                let cap = vertices.filter { $0.uv.x < 0.5 }
                #expect(cap.count == 3 && cap[0].uv.x * 16 == 3.5 && cap[0].uv.y * 8 == 0.5)
                let end = beam.point(beam.count) - a + side / 256
                let p = cap[0].position
                #expect(simd_distance(end, [p.x, p.y, p.z]) < 0.0001)
            }
            pose.position = (a + b) * 0.5 + side * 1.25
            stage.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat)
            let active = try await image(true)
            let base = try await image(false)
            let replay = try await image(true)
            func bright(_ component: Int) -> Int {
                stride(from: component, to: base.count, by: 4).filter { Int(active[$0]) > Int(base[$0]) + 16 }.count
            }
            #expect((bright(0) > 10) == (color != .green))
            #expect((bright(1) > 10) == (color != .red))
            #expect(bright(2) == 0)
            #expect(active.elementsEqual(replay))
        }
    }
#endif

#if canImport(Metal)
    // ae9ba34 EUR Particle_BeamDraw, regular daylight map. The FT4 uses
    // the right-hand depth, rows 104–108 and no additive blend.
    @Test(.needsDisc, .needsMetal)
    @MainActor func combatStarterCordFrame() async throws {
        let resources = try TestDisc.combatAssets()
        var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
        let stage = try Stage { _ in }
        stage.install(world)
        try #require(stage.hasCombatPalette == true)
        let map = try #require(stage.output.scene.root.children.first { $0.name == world.map.location.title })
        let cord = try #require(map.children.first { $0.name == "Starter cord" })
        let smoke = try #require(map.children.first { $0.name == "Weapon and contact particles" })
        func image(wire: Bool, exhaust: Bool) async throws -> [UInt8] {
            cord.isVisible = wire
            smoke.isVisible = exhaust
            let shot = await stage.output.renderImage(size: CGSize(width: 640, height: 360), shaderTime: 0)
            return try #require(shot).rgba8Pixels
        }

        for weapon in [Weapon.chainsaw, .drill] {
            world.reset()
            world.combatKey(.select(weapon), down: true)
            world.combatKey(.aim, down: true)
            for _ in 1...88 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            let line = try #require(world.combat?.effects.starterCord)
            let sprites = try #require(world.combat?.effects.sprites)
            #expect(!sprites.isEmpty && sprites.allSatisfy(\.smoke))
            let a = line.right, b = line.left
            for bucket in [0, 24, 32, 63, 64, 127, 158, 159] {
                let vertices = BeamMesh.vertices(
                    line, view: CameraView(CameraPose(position: [0, 0, Float(bucket) / 32], yaw: 0, pitch: 0)),
                    origin: a, fov: world.defaultFOV)
                if bucket == 0 || bucket == 159 {
                    #expect(vertices.isEmpty)
                    continue
                }
                try #require(vertices.count == 6)
                #expect(vertices[0].uv.x * 16 == 10.5 && vertices[5].uv.x * 16 == 13.5)
                #expect(vertices.allSatisfy { $0.uv.y * 8 == Float(bucket >> 5) + 0.5 })
                let end = vertices[1].position
                #expect(simd_distance(b - a, [end.x, end.y, end.z]) < 0.0001)
            }
            let side = simd_normalize(SIMD3<Float>(a.z - b.z, 0, b.x - a.x))
            var pose = world.camera
            pose.yaw = atan2(-side.x, side.z)
            pose.pitch = 0
            pose.position = (a + b) * 0.5 + side * 1.25
            // Harry stands between the camera and the cord.
            stage.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat, hidesHarry: true)
            let base = try await image(wire: false, exhaust: false)
            let starter = try await image(wire: true, exhaust: false)
            let running = try await image(wire: false, exhaust: true)
            let repeatFrame = try await image(wire: true, exhaust: false)
            let pixels = stride(from: 0, to: base.count, by: 4)
            let changed = pixels.filter { abs(Int(starter[$0]) - Int(base[$0])) > 2 }
            #expect(changed.count > 5)
            // 1.25 m selects row 105. Its (5,5,7) texel at full white
            // modulates to (9,9,13), independent of the scene underneath.
            let colours = changed.map { i in starter[i..<(i + 3)].map { (Int($0) * 31 + 127) / 255 } }
            #expect(colours.contains([9, 9, 13]))
            #expect(pixels.filter { Int(running[$0]) > Int(base[$0]) + 2 }.count > 5)
            #expect(starter.elementsEqual(repeatFrame))
            for _ in 1...65 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            #expect(world.combat?.effects.starterCord == nil)
            stage.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat)
            let released = try await image(wire: true, exhaust: true)
            let hidden = try await image(wire: false, exhaust: true)
            #expect(released.elementsEqual(hidden))
        }
    }
#endif

#if canImport(Metal)
    import simd
    @Test(.needsDisc, .needsMetal)
    @MainActor func combatAirFrame() async throws {
        try await checkEnemyFrames([.ground, .hover, .glide])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatScratcherFrame() async throws {
        try await checkEnemyFrames([.scratcherCeiling, .scratcherGround])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatCreeperFrame() async throws {
        try await checkEnemyFrames([.creepers])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatRomperFrame() async throws {
        try await checkEnemyFrames([.rompers])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatStalkerFrame() async throws {
        try await checkEnemyFrames([.stalkers])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatMumblerFrame() async throws {
        try await checkEnemyFrames([.mumblers])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatWormheadFrame() async throws {
        try await checkEnemyFrames([.wormheads])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatNightFlutterFrame() async throws {
        try await checkEnemyFrames([.nightFlutter])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatPuppetFrame() async throws {
        try await checkEnemyFrames([.nurses])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatLarvalStalkerFrame() async throws {
        try await checkEnemyFrames([.larvalStalkers])
    }

    @Test(.needsDisc, .needsMetal)
    @MainActor func combatBloodsuckerFrame() async throws {
        try await checkEnemyFrames([.bloodsuckers])
    }

    @MainActor private func checkEnemyFrames(_ presets: [CombatOpponents]) async throws {
        let fixture = try EnemyFrameFixture()
        for preset in presets {
            fixture.reset(preset)
            switch preset {
            case .creepers: try await fixture.checkCreepers()
            case .rompers: try await fixture.checkRompers()
            case .stalkers: try await fixture.checkStalkers()
            case .mumblers: try await fixture.checkMumblers()
            case .wormheads: try await fixture.checkWormheads()
            case .nurses: try await fixture.checkPuppets()
            case .larvalStalkers: try await fixture.checkLarvalStalkers()
            case .bloodsuckers: try await fixture.checkBloodsuckers()
            case .scratcherGround, .scratcherCeiling:
                try await fixture.checkScratcher(overhead: preset == .scratcherCeiling)
            default: try await fixture.checkAirScreamer(hovering: preset == .hover)
            }
        }
        try await fixture.checkRemoval()
    }

    /// Keep a single installed stage and its original nodes across restarts.
    /// Reinstalling the scene here would hide stale textures and unused slots.
    @MainActor private final class EnemyFrameFixture {
        private let resources: CombatAssets
        private var world: World
        private let stage: Stage
        private var rules: CombatRules
        private lazy var pose = world.camera
        // Character slots 0...2 are Harry, his weapon and the opening NPC.
        private lazy var actors = stage.output.scene.root.children.filter { $0.name == "Character" }
        private var slot = 3

        init() throws {
            resources = try TestDisc.combatAssets()
            let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
            stage = try Stage { _ in }
            self.world = world
            rules = try #require(world.combat?.status.rules)
            stage.install(world)
            render()
            #expect(stage.visibleEnemies == 2)
            try #require(actors.count == 5)
        }

        func reset(_ preset: CombatOpponents) {
            rules.opponents = preset
            world.reset(combatRules: rules)
        }

        private func render() {
            stage.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat)
        }

        private func image(_ visible: Bool) async throws -> [UInt8] {
            actors[slot].isVisible = visible
            let shot = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
            return try #require(shot).rgba8Pixels
        }

        private func bird() throws -> AirScreamer {
            guard let bird = world.combat?.enemies.first as? AirScreamer else { throw EnemyFrameError.noActor }
            return bird
        }

        private func silhouette() async throws -> Set<Int> {
            let without = try await image(false)
            let withEnemy = try await image(true)
            var pixels = Set<Int>()
            for i in stride(from: 0, to: without.count, by: 4) {
                if without[i] != withEnemy[i] || without[i + 1] != withEnemy[i + 1]
                    || without[i + 2] != withEnemy[i + 2]
                {
                    pixels.insert(i / 4)
                }
            }
            return pixels
        }

        func checkCreepers() async throws {
            let player = try #require(world.visiblePlayer)
            for i in [1, 0] {
                guard let actor = world.combat?.enemies[i] as? Creeper else { throw EnemyFrameError.noActor }
                let vertices = actor.pose.positions(model: resources.creeper.model)
                let center = vertices.reduce(SIMD3<Float>.zero, +) / Float(vertices.count)
                #expect(center.y > 0 && center.y < 0.4)
                slot = 3 + i
                pose.position = center + [0, 0.3, -1.7]
                pose.yaw = .pi
                pose.pitch = atan2(0.3, 1.7)
                render()
                #expect(stage.visibleEnemies == 2)
                let mask = try await silhouette()
                #expect(
                    mask.count > 120 && mask.contains { abs(($0 % 320) - 160) < 20 && abs(($0 / 320) - 90) < 20 })
                if i == 1 { continue }
                let close = pose
                // Place Harry on the ray to this actor, then hide Harry.
                let delta = center - player.position
                pose.position = player.position - 0.3 * delta + [0, 1.0, 0]
                pose.yaw = atan2(delta.x, -delta.z)
                pose.pitch = atan2(pose.position.y - center.y, 1.3 * sqrt(delta.x * delta.x + delta.z * delta.z))
                render()
                let occluded = try await silhouette()
                stage.render(
                    camera: pose, fov: world.defaultFOV, player: nil, hero: resources.hero, combat: world.combat)
                let exposed = try await silhouette()
                #expect(exposed.count > 25 && exposed.subtracting(occluded).count > 20)
                pose = close
                for _ in 0..<72 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
                render()
                let moved = try await silhouette()
                #expect(moved.count > 80 && mask.symmetricDifference(moved).count > 50)
                reset(.ground)
                render()
                #expect(stage.visibleEnemies == 1)
                slot = 4
                let cleared = try await silhouette()
                #expect(cleared.isEmpty)
                slot = 3
                let swapped = try await silhouette()
                #expect(swapped.count > 100 && mask.symmetricDifference(swapped).count > 50)
            }
        }

        /// A pair that only darkens the street in every lighting mode, a corpse that fades and an opaque model
        /// in the same slot.
        func checkStalkers() async throws {
            for i in [1, 0] {
                slot = 3 + i
                try frameStalker(i)
                #expect(stage.visibleEnemies == 2)
                let mask = try await silhouette()
                #expect(mask.count > 200 && centred(mask))
                for mode in [LightingMode.dynamic, .enhanced, .original] {
                    try stage.setLighting(mode)
                    #expect(try await shade() > 1000, "\(mode)")
                }
            }

            try await checkFading()

            slot = 3
            reset(.ground)
            pose.position = try bird().position + [3, 0.5, 0]
            pose.yaw = -.pi / 2
            pose.pitch = 0
            render()
            #expect(try await silhouette().count > 200)
        }

        /// The Stalkers' slots with an opaque model. It hides what is behind it, so
        /// some of its pixels are brighter than the street. The next preset turns
        /// the same slots translucent.
        func checkMumblers() async throws {
            for i in [1, 0] {
                slot = 3 + i
                try frameStalker(i, of: resources.mumbler.model)
                #expect(stage.visibleEnemies == 2)
                let mask = try await silhouette()
                #expect(mask.count > 200 && centred(mask))
                #expect(try await brightens())
            }

            reset(.stalkers)
            try frameStalker(0)
            #expect(try await shade() > 1000)
        }

        /// Both slots draw the Wormhead, and the Groaner takes its place after a restart.
        func checkWormheads() async throws {
            var masks = [Set<Int>]()
            for preset in [CombatOpponents.wormheads, .groaners] {
                reset(preset)
                for i in [1, 0] {
                    slot = 3 + i
                    let enemy = try #require(world.combat?.enemies[i])
                    let model = preset == .wormheads ? resources.wormhead : resources.dog
                    #expect(enemy.figure?.model.name == model.name)
                    pose.position = enemy.position + [0, 0.5, 2]
                    pose.yaw = 0
                    pose.pitch = 0
                    render()
                    #expect(stage.visibleEnemies == 2)
                    let mask = try await silhouette()
                    #expect(mask.count > 200)
                    masks.append(mask)
                }
            }
            #expect(masks[1].symmetricDifference(masks[3]).count > 50)
        }

        /// Two small shadows. One is chased until it is gone.
        func checkLarvalStalkers() async throws {
            for i in [1, 0] {
                slot = 3 + i
                try frameLarva(i)
                #expect(stage.visibleEnemies == 2)
                #expect(centred(try await silhouette()))
                #expect(try await shade() > 300)
            }

            let marks: [Float] = [0.01, 0.35, 0.7]
            var shades = [Int](), first: Int?, ticks = 0
            while shades.count < marks.count && ticks < 120 * 90 {
                world.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
                ticks += 1
                let figures = world.combat?.figures ?? []
                first = first ?? figures.firstIndex { ($0?.fade ?? 0) > 0 }
                guard let first, let figure = figures[first], figure.fade > marks[shades.count] else { continue }

                slot = 3 + first
                try frameLarva(first)
                shades.append(try await shade())
            }
            try #require(shades.count == marks.count)
            #expect(shades[1] < shades[0] && shades[2] < shades[1], "\(shades)")
            try checkDeparture()
        }

        private func frameLarva(_ i: Int) throws {
            guard let actor = world.combat?.enemies[i] as? LarvalStalker else { throw EnemyFrameError.noActor }
            look(at: actor.pose, of: resources.larvalStalker.model)
        }

        /// Three worms on one spot, each in a motion of its own.
        func checkBloodsuckers() async throws {
            // The stage makes the third slot when the third worm first appears.
            render()
            actors = stage.output.scene.root.children.filter { $0.name == "Character" }
            try #require(actors.count == 6)

            var masks = [Set<Int>]()
            for i in [2, 1, 0] {
                guard let worm = world.combat?.enemies[i] as? Bloodsucker else { throw EnemyFrameError.noActor }

                slot = 3 + i
                look(at: worm.pose, of: resources.bloodsucker.model)
                #expect(stage.visibleEnemies == 3)
                masks.append(try await silhouette())
                #expect(masks.last?.count ?? 0 > 200)
            }
            #expect(masks[0] != masks[1] && masks[1] != masks[2])
        }

        /// Two Nurses with different heads and clothes, then the Doctor and the first Nurse again in the same slot.
        func checkPuppets() async throws {
            var colors = [SIMD3<Float>](), masks = [Set<Int>]()
            for (preset, i) in [(CombatOpponents.nurses, 1), (.nurses, 0), (.doctor, 0), (.nurses, 0)] {
                reset(preset)
                slot = 3 + i
                guard let puppet = world.combat?.enemies[i] as? Puppet else { throw EnemyFrameError.noActor }
                look(at: puppet.pose, of: puppet.assets.model(puppet.look))
                #expect(stage.visibleEnemies == (preset == .nurses ? 2 : 1))
                let mask = try await silhouette()
                #expect(mask.count > 200 && centred(mask))
                masks.append(mask)
                colors.append(try await tint(of: mask))
            }

            #expect(masks[1] == masks[3] && simd_distance(colors[1], colors[3]) < 0.5)
            #expect(simd_distance(colors[0], colors[1]) > 4 && simd_distance(colors[1], colors[2]) > 4, "\(colors)")
        }

        /// The mean colour of the actor in the current slot.
        private func tint(of pixels: Set<Int>) async throws -> SIMD3<Float> {
            let picture = try await image(true)
            let sum = pixels.reduce(SIMD3<Float>.zero) { sum, i in
                sum + SIMD3(Float(picture[i * 4]), Float(picture[i * 4 + 1]), Float(picture[i * 4 + 2]))
            }
            return sum / Float(pixels.count)
        }

        private func brightens() async throws -> Bool {
            let without = try await image(false), with = try await image(true)
            let dither = 1
            return without.indices.contains { $0 % 4 != 3 && Int(with[$0]) - Int(without[$0]) > dither }
        }

        /// Shoots until one of them is gone and compares its body along the way.
        private func checkFading() async throws {
            rules.difficulty = .easy
            reset(.stalkers)
            world.combatKey(.select(.shotgun), down: true)
            world.combatKey(.aim, down: true)

            let marks: [Float] = [0.01, 0.35, 0.7]
            var shades = [Int](), corpse: Int?, ticks = 0
            while shades.count < marks.count && ticks < 120 * 24 {
                world.combatKey(.attack, down: ticks > 48 && (ticks / 24).isMultiple(of: 2))
                world.advance(seconds: 1.0 / 120, controls: [], running: false)
                ticks += 1
                let figures = world.combat?.figures ?? []
                corpse = corpse ?? figures.firstIndex { ($0?.fade ?? 0) > 0 }
                guard let corpse, let figure = figures[corpse], figure.fade > marks[shades.count] else { continue }

                slot = 3 + corpse
                try frameStalker(corpse)
                shades.append(try await shade())
            }
            try #require(shades.count == marks.count)
            #expect(shades[0] > 1000 && shades[1] < shades[0] && shades[2] < shades[1] / 2, "\(shades)")
            try checkDeparture()
        }

        /// A body that is gone leaves the stage too, and its slot does not get in the way of a new stage.
        private func checkDeparture() throws {
            var ticks = 0
            while world.combat?.figures.contains(where: { $0 == nil }) == false && ticks < 120 * 6 {
                world.advance(seconds: 1.0 / 120, controls: [], running: false)
                ticks += 1
            }
            let left = try #require(world.combat).figures.count { $0 != nil }
            try #require(left < 2)
            render()
            #expect(stage.visibleEnemies == left)

            let fresh = try Stage { _ in }
            fresh.install(world)
            fresh.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat)
            #expect(fresh.visibleEnemies == left)
        }

        /// How much the actor in the current slot darkens the picture. It must not brighten a single pixel.
        private func shade() async throws -> Int {
            let without = try await image(false), with = try await image(true)
            let dither = 1
            var sum = 0
            for i in without.indices where i % 4 != 3 {
                let change = Int(without[i]) - Int(with[i])
                if change < -dither {
                    Issue.record("Brighter by \(-change) at \(i / 4)")
                    break
                }
                sum += change
            }
            return sum
        }

        private func frameStalker(_ i: Int, of model: CharacterModel? = nil) throws {
            guard let actor = world.combat?.enemies[i] as? Stalker else { throw EnemyFrameError.noActor }
            look(at: actor.pose, of: model ?? resources.stalker.model)
        }

        /// A pair that runs up to Harry, one JACK on top of him and a different
        /// model in the same slot.
        func checkRompers() async throws {
            for i in [1, 0] {
                slot = 3 + i
                _ = try frame(i)
                #expect(stage.visibleEnemies == 2)
                let mask = try await silhouette()
                #expect(mask.count > 200 && centred(mask))
            }

            let standing = try await silhouette()
            for _ in 0..<12 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            render()
            let moved = try await silhouette()
            #expect(moved.count > 100 && standing.symmetricDifference(moved).count > 50)

            var ticks = 0
            while world.combat?.injury.pin?.stage != .held && ticks < 600 {
                world.advance(seconds: 1.0 / 120, controls: [], running: false)
                ticks += 1
            }
            let holder = try #require((0..<2).first { jack($0)?.state.control == .pin })
            try await checkHold(holder)

            reset(.ground)
            render()
            #expect(stage.visibleEnemies == 1)
            slot = 4
            let cleared = try await silhouette()
            #expect(cleared.isEmpty)
            slot = 3
            pose.position = try bird().position + [3, 0.5, 0]
            pose.yaw = -.pi / 2
            pose.pitch = 0
            render()
            let swapped = try await silhouette()
            #expect(swapped.count > 200 && standing.symmetricDifference(swapped).count > 100)
        }

        /// From above JACK hides a part of Harry. From the ground Harry's body
        /// hides a part of JACK.
        private func checkHold(_ holder: Int) async throws {
            let center = try frame(holder)
            let player = try #require(world.visiblePlayer)
            #expect(simd_distance(SIMD2(center.x, center.z), SIMD2(player.position.x, player.position.z)) < 1)

            func hidden(_ target: Int, by other: Int) async throws -> Int {
                actors[other].isVisible = true
                slot = target
                let covered = try await silhouette()
                actors[other].isVisible = false
                let whole = try await silhouette()
                actors[other].isVisible = true
                #expect(whole.count > 200)
                return whole.subtracting(covered).count
            }
            pose.position = center + [0, 2, 0.01]
            pose.yaw = 0
            pose.pitch = .pi / 2
            render()
            let harry = 0, jack = 3 + holder
            let above = try await hidden(harry, by: jack)
            #expect(above > 100)

            pose.position = [center.x + 2, 0.1, center.z]
            pose.yaw = -.pi / 2
            pose.pitch = 0
            render()
            let below = try await hidden(jack, by: harry)
            #expect(below > 20)
        }

        private func jack(_ i: Int) -> Romper? { world.combat?.enemies[i] as? Romper }

        /// Points the camera at a JACK from 1.7 m and returns his centre.
        private func frame(_ i: Int) throws -> SIMD3<Float> {
            guard let actor = jack(i) else { throw EnemyFrameError.noActor }
            return look(at: actor.pose, of: resources.romper.model)
        }

        /// Points the camera at a pose from 1.7 m and returns its centre.
        @discardableResult
        private func look(at body: EnemyPose, of model: CharacterModel) -> SIMD3<Float> {
            let vertices = body.positions(model: model)
            let center = vertices.reduce(SIMD3<Float>.zero, +) / Float(vertices.count)
            pose.position = center + [0, 0.3, -1.7]
            pose.yaw = .pi
            pose.pitch = atan2(0.3, 1.7)
            render()
            return center
        }

        private func centred(_ pixels: Set<Int>) -> Bool {
            pixels.contains { abs(($0 % 320) - 160) < 24 && abs(($0 / 320) - 90) < 24 }
        }

        func checkScratcher(overhead: Bool) async throws {
            guard let actor = world.combat?.enemies.first as? HangedScratcher else { throw EnemyFrameError.noActor }
            let model = resources.scratcher.model
            let initial = actor.pose.positions(model: model)
            let center = initial.reduce(SIMD3<Float>.zero, +) / Float(initial.count)
            #expect(overhead ? center.y > 2.7 : center.y < 1)
            pose.position = center + [3, 0, 0]
            pose.yaw = -.pi / 2
            pose.pitch = 0
            render()
            #expect(stage.visibleEnemies == 1)
            let mask = try await silhouette()
            #expect(mask.count > 200 && mask.contains { abs(($0 % 320) - 160) < 24 && abs(($0 / 320) - 90) < 24 })
            if !overhead {
                // With Harry between the camera and SLT, the depth pass
                // must remove at least part of the Scratcher silhouette.
                let player = try #require(world.visiblePlayer)
                pose.position = player.position + [0, 0.68, -1.2]
                pose.yaw = .pi
                render()
                let occluded = try await silhouette()
                stage.render(
                    camera: pose, fov: world.defaultFOV, player: nil, hero: resources.hero, combat: world.combat)
                let exposed = try await silhouette()
                #expect(exposed.count > 200 && exposed.subtracting(occluded).count > 100)
                pose.position = center + [3, 0, 0]
                pose.yaw = -.pi / 2
            }
            for _ in 0..<72 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            render()
            let moved = try await silhouette()
            #expect(moved.count > 100 && mask.symmetricDifference(moved).count > 50)
            // A different model in the same slot must replace both UVs
            // and texture before the next Scratcher restart.
            reset(.hover)
            pose.position = try bird().position + [3, 0.5, 0]
            render()
            let swapped = try await silhouette()
            #expect(swapped.count > 200 && mask.symmetricDifference(swapped).count > 100)
        }

        func checkAirScreamer(hovering: Bool) async throws {
            let first = try bird()
            pose.position = first.position + [3, 0.5, 0]
            pose.yaw = -.pi / 2
            pose.pitch = 0
            render()
            #expect(stage.visibleEnemies == 1)
            let mask = try await silhouette()
            #expect(mask.count > 200)
            #expect(mask.contains { abs(($0 % 320) - 160) < 32 && abs(($0 / 320) - 90) < 70 })
            let model = first.model
            #expect(model.name == (first.species == .nightFlutter ? "BD2" : "BIRD"))
            let initial = first.pose.positions(model: model)
            #expect(initial.count == model.uvs.count)
            for _ in 0..<18 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
            let next = try bird()
            render()
            let current = try await silhouette()
            #expect(current.count > 200 && mask.symmetricDifference(current).count > 50)
            let v = next.pose.positions(model: model)
            let origin = next.position - first.position
            #expect(zip(v, initial).contains { length($0.0 - $0.1 - origin) > 0.02 })
            let firstNeck = first.pose[AirScreamerPoint.beak[1]] &- first.pose[AirScreamerPoint.body[0]]
            let nextNeck = next.pose[AirScreamerPoint.beak[1]] &- next.pose[AirScreamerPoint.body[0]]
            #expect(firstNeck != nextNeck)
            if hovering {
                // Strike the airborne actor. The same slot must still render on the ground.
                world.combatKey(.select(.shotgun), down: true)
                world.combatKey(.aim, down: true)
                for i in 0..<290 {
                    if i == 42 { world.combatKey(.attack, down: true) }
                    world.advance(seconds: 1.0 / 120, controls: [], running: false)
                }
                let fallen = try bird()
                #expect(fallen.position.y < 0.1 && world.combat?.status.enemies == 0)
                pose.position = fallen.position + [3, 0.3, 0]
                render()
                let grounded = try await silhouette()
                #expect(grounded.count > 50)
            }
        }

        func checkRemoval() async throws {
            reset(.groaners)
            render()
            #expect(stage.visibleEnemies == 2)
            stage.render(camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero)
            #expect(stage.visibleEnemies == 0)
            let removed = try await silhouette()
            #expect(removed.isEmpty)
        }
    }

    private enum EnemyFrameError: Error { case noActor }
#endif

#if canImport(Metal)
    @Test(.needsDisc, .needsMetal)
    @MainActor func combatPoolFrame() async throws {
        let resources = try TestDisc.combatAssets()
        var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
        let stage = try Stage { _ in }
        stage.install(world)
        try #require(stage.hasCombatPalette == true)
        let map = try #require(stage.output.scene.root.children.first { $0.name == world.map.location.title })
        let effects = try #require(map.children.first { $0.name == "Weapon and contact particles" })
        var pose = world.camera
        func render() {
            stage.render(
                camera: pose, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                combat: world.combat)
            // Isolate the material on the pavement, even under a corpse.
            for child in stage.output.scene.root.children where child.name == "Character" { child.isVisible = false }
        }
        func image(_ visible: Bool) async throws -> [UInt8] {
            effects.isVisible = visible
            let shot = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
            return try #require(shot).rgba8Pixels
        }
        for kind in [CombatOpponents.hover, .scratcherCeiling] {
            var rules = try #require(world.combat?.status.rules)
            rules.opponents = kind
            world.reset(combatRules: rules)
            world.combatKey(.select(.rifle), down: true)
            world.combatKey(.aim, down: true)
            for t in 0..<1200 {
                if t == 60 { world.combatKey(.attack, down: true) }
                if t == 360 {
                    world.combatKey(.attack, down: false)
                    world.combatKey(.aim, down: false)
                }
                world.advance(seconds: 1.0 / 120, controls: [], running: false)
            }
            let fx = try #require(world.combat?.effects)
            try #require(fx.pools.count == 3 && fx.sprites.isEmpty && fx.flash == nil)
            let pool = try #require(fx.pools.first)
            #expect(pool.tile(0, 0).palette == (kind == .hover ? 0 : 6))
            pose.position = pool.vertex(2, 2) + [0, 1.2, 0.12]
            pose.yaw = 0
            pose.pitch = atan2(1.2, 0.12)
            render()
            let withPool = try await image(true)
            let clean = try await image(false)
            var covered = 0
            // Inside the central part of the 4 × 4 grid.
            for y in 72..<108 {
                for x in 142..<178 {
                    let i = (320 * y + x) * 4
                    if Int(clean[i + 2]) - Int(withPool[i + 2]) >= 8 { covered += 1 }
                }
            }
            #expect(covered > 200)
            let repeatFrame = try await image(true)
            #expect(repeatFrame.elementsEqual(withPool))
            world.reset()
            render()
            let cleared = try await image(true)
            let hidden = try await image(false)
            #expect(cleared.elementsEqual(hidden) && world.combat?.effects.pools.isEmpty == true)
        }
    }
#endif

/// The original has no fog in the light of the flashlight. Enhanced keeps that of the day there, because its light
/// reaches farther.
@Test @MainActor func enhancedKeepsItsFogAtNight() {
    let material = ShaderMaterial(shaderID: OpeningFog.id)
    let night = OpeningLight(night: .on)
    func ramp(_ light: OpeningLight, enhanced: Bool) -> Float {
        light.applyFog(to: material, enhanced: enhanced)
        return material.parameters.vector3.x
    }

    #expect(ramp(night, enhanced: false) == -1)
    #expect(ramp(night, enhanced: true) == ramp(.street, enhanced: true))
    #expect(MapEnvironment.openingFog(enabled: true, under: night).density == 0.125)
}

/// Only Enhanced keeps the frame in floating point until one dithered step at the end. The other modes and a new
/// location keep the rounding of their shaders.
@Test(.needsDisc, .needsMetal)
@MainActor func enhancedRoundsTheFrameOnce() throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }, renderer = stage.output.runtime.renderer
    stage.install(world)

    for mode in [LightingMode.original, .dynamic, .enhanced, .original, .enhanced] {
        try stage.setLighting(mode)
        #expect(renderer.hdrOrdering == (mode == .enhanced ? .always : .temporalOnly), "\(mode)")
        #expect(renderer.outputDithering == (mode == .enhanced), "\(mode)")
    }

    stage.install(world)
    #expect(renderer.hdrOrdering == .temporalOnly && !renderer.outputDithering)
}
