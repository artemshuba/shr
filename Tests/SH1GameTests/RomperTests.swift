import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func romperDisc() throws -> Library {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    return try Library(url: URL(fileURLWithPath: path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperAssets() throws {
    let disc = try romperDisc()
    let bank = try RomperAssets(disc)
    #expect(bank.model.name == "JACK")
    #expect(bank.model.frameCount == 163 && bank.model.jointCount == 16)
    // PAL overlay pairs 1...21, independent reads from +0x2339c.
    var check: UInt32 = 0
    for m in RomperMotion.allCases {
        let t = bank.tracks[m]
        for x in [m.rawValue,t.keys.lowerBound,t.keys.upperBound,t.link,t.rate,t.next?.rawValue ?? -1] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(check == 0x924d8938 && bank.tracks[.walk].keys == 147...162)
    #expect(bank.tracks[.release].next == .recover && bank.tracks[.recover].next == .crouch)
    let map = try disc.file("VIN/MAP2_S02.BIN")
    for offset in [0x1c8,0x1d15c,0x1e8dc,0x1e914,0x1f048,0x1f04c,0x1f0e4,0x1f5c0,0x23670,0x1fb50] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try RomperAssets.validate(mutated) }
    }
    for offset in [0x233bc,0x23430,0x235c8,0x2364e] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) {
            try EnemyTracks<RomperMotion>(mutated,at: 0x2339c,frames: 163)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperHull() throws {
    // EUR Romper_CollisionUpdate + Chara_CollisionShapeOffsetsUpdate.
    // Once rows link at the terminal key. Loop rows include that key.
    let assets = try RomperAssets(romperDisc())
    let expected: [UInt32] = [
        0x9cb39507,0xc7107b37,0xfec8e57e,0x256e95a4,0x01550be7,0xc7feeab9,
        0xf620293f,0x70b58ed0,0x2e513203,0x25c9788b,0x5ea82cf3,0xfaa58511,
        0xa85b2fbc,0xfda85ce2,0xea0b5c5c,0x69adb611,0x04a8b080,0x70d2f4c7,
        0xc79d7960,0xc79d7960,0xb9ca8020
    ]
    var count = 0
    for motion in RomperMotion.allCases {
        let t = assets.tracks[motion]
        var check: UInt32 = 0
        for active in [false,true] {
            let stop = active ? t.keys.upperBound + (t.next == nil ? 1 : 0) : t.keys.lowerBound+1
            for key in t.keys.lowerBound..<stop {
                for alpha in stride(from: 0, to: 4096, by: 1001) {
                    let hull = RomperHull(motion,active: active,frame: key,fraction: alpha,assets: assets)
                    let cylinder = ActorCylinder(position: .zero,yaw: (key*17 + alpha)&4095,shape: hull.shape)
                    let box = try #require(cylinder.inner)
                    let c = CombatSpace.native(box.center)
                    let o = CombatSpace.native([cylinder.point.x,0,cylinder.point.y])
                    let q = GroanerMovement.q
                    let row = [hull.keepsAttack ? 1 : 0,-q(box.top),-q(cylinder.bottom),-q(box.bottom),c.y,
                               q(cylinder.radius),q(box.radius),c.x,c.z,o.x,o.z]
                    for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                    count += 1
                }
            }
        }
        #expect(check == expected[motion.rawValue-1], "JACK collision, motion \(motion)")
    }
    #expect(count == 1170)
}

// MAP2_S02 playback and both native drive tables. Feed four seconds
// to each incoming status at each rate. Compare keys, transforms,
// remapped phase, post-landing speed, takeoff impulses and group flags.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperClock() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [UInt32] = [
        0xa9086b8c,0x96dfe8ea,0xc97ea0c5,0x8f159ef8,0xa255693b,0x8f19c853,
        0x47a48589,0x35f6eddf,0xea6b5462,0xfe4e3a1a,0x38d4cc14,0x230ea128,
        0xde103cc2,0x571cfabf,0x407130f6,0x29b417ae,0x02bad6b8,0x672f9e57,
        0xfd993ed6,0x386926ea,0xaaa36c7f,0x830955f5,0xd0e4cbc8,0x193433e7,
        0x0ef07bb1,0x679f57c3,0x1cb3af19,0x6727f102,0x7d58eb24,0xc9fefcdc,
        0x4f595823,0x354a37ea,0x7432696a,0x41c6ca7f,0x9d525e6a,0x218eba20,
        0xfc7f4d64,0x82435f42,0x885c0648,0xd86cd94f,0xaf65c57b,0x41170bf6,
        0xac18eae1,0xa8b689e0,0xb68ccbbd,0x4568e93b,0x00a5f4d9,0xc8d3127a,
        0x711c4e1b,0x19c8cf17,0x4cc85455,0x540360dc,0x6a900fe1,0x634ac420,
        0x0041cda0,0xb7763afc,0x8a77cde5,0xf1656660,0xe2e70b61,0x720077e5,
        0x850b3361,0x63295804,0x0d91b05b,0x5c9dd490,0x5b2ed141,0xa037e2bc,
        0x959fc165,0x93b10fc0,0x4db81628,0xeaf780a8,0x7dfdb03e,0x53dde039,
        0xba956099,0x33a414e0,0x3e2068e0,0x8e683803,0xd61300e0,0x5ca9d93a,
        0xc98cf568,0xf6cc0485,0x2cd38f0b,0xb96bdec4,0x0ecbecda,0xf9ccae18
    ]
    for hz in [25,120] {
        for status in 2...43 {
            let m = try #require(RomperMotion(rawValue: status/2))
            var a = RomperControl(yaw: 0,assets: assets)
            a.control = m == .miss ? 5 : m == .walk ? 2 : 3
            a.locked = true
            a.entry = m == .creep ? 2 : m == .startRun ? (status == 38 ? 18 : 7) : 0
            if status%2 == 0 { a.clock.link(m) }
            else {
                a.clock = RomperPlayback(m, tracks: assets.tracks)
                if status == 39 { a.clock.resume(.startRun,time: 116*4096) }
            }
            var check: UInt32 = 0
            for tick in 0..<(hz*4) {
                let dt = ((tick+1)*4096)/hz - tick*4096/hz
                a.yaw = (tick%90<45 ? tick : 90-tick)*17
                if a.clock.active {
                    switch a.clock.motion {
                    case .walk: a.walkCycle(assets)
                    case .run,.turnRight,.turnLeft: a.runCycle(assets)
                    case .creep: a.speed = 6000 + tick*37
                    default: break
                    }
                }
                if tick%10 == 0 { a.fallSpeed = 0 }
                a.animate(delta: dt, assets: assets)
                let clock = a.clock
                let sample = clock.sample
                let state = clock.motion.rawValue*2 + (clock.active ? 1 : 0)
                let data = [a.control,state,clock.time,clock.key,clock.alpha,sample.frame,sample.next,
                            Int(sample.fraction*4096),a.speed,a.fallSpeed,a.phase,a.drive,a.entry,a.runRate,
                            a.twist,a.locked ? 1 : 0,a.locked ? 3 : 0]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[(hz == 25 ? 0 : 42) + status - 2])
        }
    }
}

@Test func combatRomperContacts() throws {
    // EUR 54 is a grab with zero initial damage. Exhaustive positive Z
    // sweeps with the native default box, side offset, height limits
    // and CharaCollisionState_Ignore. Hash includes each point.
    let street = try combatStreet()
    let expected: [UInt32] = [0x7e3d8cd6,0x584b8fba,0xb9d894ef,0xb10b8df2,0,0]
    #expect(RomperGrab.attack.rawValue == 54 && RomperGrab.attack.damage == 0)
    for k in 0..<6 {
        let y = [-3276,-3276,0,-6800,-8191,-8192][k]
        var check: UInt32 = 0
        for z in 0..<8192 {
            let actor = CombatSpace.world([k == 1 ? 900 : 0,0,z])
            let target: BodyVolume? = k == 5 ? nil : .harry(actor)
            var sweep = MeleeSweep()
            let grab = RomperGrab(key: 5,yaw: 0,audible: true)
            let hit = grab.contact(&sweep,from: [0,y,0],eye: [0,1,0],player: target,collision: street)
            let p = CombatSpace.native(hit ?? .zero)
            for x in [hit == nil ? 0 : 1,p.x,p.y,p.z] {
                check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
            }
        }
        #expect(check == expected[k], "Grab contact row \(k)")
    }
}

// EUR controls 5, 10 and 11. Inject the attack result and a flat floor.
// The final case constrains Harry's X displacement to 100 Q12 units.
// Compare movement, status, both destinations, drain, blood and group
// flags through nine seconds, including the 9 -> 21 -> 12 recovery.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperJump() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [UInt32] = [
        0x00919126,0x26e486a0,0x6c847827,0xc90b55d6,0x78a7d18e,
        0xb84e14ef,0xb84e14ef,0x78a7d18e,0x475e8b55,0xc9d2e8fa,
        0x7064a149,0x3d1ae529,0xb96a1a57,0xe166e9e7,0x6a2397f2,
        0xc2555f44,0xc2555f44,0x6a2397f2,0xc59c9176,0xd739aba6
    ]
    for hz in [25,120] {
        for i in 0..<10 {
            let yaw = [0,192,-305,412,0,0,0,0,0,133][i]
            var a = RomperControl(yaw: yaw,assets: assets)
            a.clock = RomperPlayback(.run,tracks: assets.tracks,key: 119)
            a.clock.link(.leap)
            a.speed = 11000
            a.control = 5
            a.locked = true
            let x = [0,800,-1000,2500,0,0,0,0,0,-2533][i]
            let target = RomperTarget(point: [x,0,i == 8 ? 5100 : 10500],
                                      yaw: [0,1302,2094,-1954,-1024,-1023,-3072,-3071,2048,-1800][i],
                                      heading: i == 2 ? 712 : -265,speed: i == 2 ? 4300 : (i == 3 ? 8100 : 0),
                                      floor: i == 3 ? -740 : 0)
            var p = SIMD3<Int>.zero
            var random = CombatRandom()
            var check: UInt32 = 0
            for tick in 0..<(hz*9) {
                let dt = ((tick+1)*4096)/hz - tick*4096/hz
                var id = 0, sound = 0
                var drain: RomperDrain?
                switch a.control {
                case 5:
                    if let grab = a.leap(from: p,to: target,delta: dt) {
                        id = RomperGrab.attack.rawValue
                        sound = grab.audible ? 1403 : 0
                        if i != 0 && (i != 8 || grab.key == 6) {
                            a.catchPlayer(from: p,player: target) { q in
                                i == 9 ? [x + max(-100,min(q.x-x,100)),q.y] : q
                            }
                        }
                    }
                case 10:
                    let holding = tick <= hz * (i == 8 ? 1 : 3)
                    drain = a.pin(at: p,holding: holding,delta: dt,random: &random)
                case 11: a.release(random: &random)
                default: break
                }
                let offset = a.travel(delta: dt,gravity: (dt*40141) >> 12)
                let move = CombatMove(offset: offset,height: 0,material: 1)
                p = a.integrate(at: p,move: move,playerHeight: 0,delta: dt)
                a.animate(delta: dt,assets: assets)
                let state = a.clock.motion.rawValue*2 + (a.clock.active ? 1 : 0)
                let spot = a.pinTarget ?? .zero
                let blood = drain?.point ?? .zero
                let data = [a.control,state,a.clock.time,a.speed,a.fallSpeed,a.yaw,p.x,p.y,p.z,
                            a.heading,a.target.x,a.target.y,a.holdTime,a.brake,spot.x,spot.y,
                            drain?.damage ?? 0,blood.x,blood.y,blood.z,id,sound,
                            a.shouted ? 1 : 0,a.abovePlayer ? 1 : 0,a.drainReady ? 1 : 0,
                            a.locked ? 1 : 0,a.locked ? 3 : 0,Int(random.seed)]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[(hz == 25 ? 0 : 10) + i])
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperLock() throws {
    // EUR Romper_Control_3 uses distance to the remembered target, but
    // relative height and angle to the current player for the jump.
    let assets = try RomperAssets(romperDisc())
    func start(_ range: Int = 8192, yaw: Int = 0, height: Int = 0,
               available: Bool = true, falling: Bool = false, cooldown: Bool = false) -> Bool {
        var a = RomperControl(yaw: yaw,assets: assets)
        a.control = 3
        a.cooldown = cooldown
        a.fallSpeed = falling ? 1 : 0
        a.tryLeap(player: [0,height,8192],distance: range,available: available)
        if a.locked {
            #expect(a.control == 5 && a.clock.motion == .leap && !a.clock.active && a.cooldown)
        }
        return a.locked
    }
    #expect(start(1229) && start(13106))
    #expect(!start(1228) && !start(13107))
    #expect(start(yaw: -340,height: -4095) && start(yaw: 340,height: 4914))
    #expect(!start(yaw: -341) && !start(yaw: 341))
    #expect(!start(height: -4096) && !start(height: 4915))
    #expect(!start(available: false) && !start(falling: true) && !start(cooldown: true))
}
