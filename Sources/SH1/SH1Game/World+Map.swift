import SH1Assets
import SHCore
import simd

/// The maps whose tables and functions tell their story: ``MapStory``.
extension World {
    /// EventFlag_134 and EventFlag_250. See ``StoryEnemyFactory``.
    private static let laterTownFlag = 134, fedWormsFlag = 250
    /// EventFlag_129: the fire of the boiler room burns.
    private static let pitFireFlag = 129
    /// EventFlag_130: the scene before the fight there is over.
    private static let pitFightFlag = 130

    /// How hard the story is. The practice encounter has rules of its own.
    var difficulty: CombatDifficulty { playthrough.difficulty }

    // MARK: - For the picture

    /// The things that the functions of the map have put there.
    package var objects: [PlacedObject] { standing(visit?.surroundings.objects ?? []) }
    /// The light of the map while Harry's flashlight has no part in it. Nil for a map with a story of its own.
    package var mapLight: LightPreset? { visit?.light }
    /// The way of the light in a room by day, and nil while Harry carries it. Zero for none.
    package var sunlight: SIMD3<Float>? {
        let sun = roadCamera.sun
        return sun == .harry ? nil : sun.direction ?? .zero
    }
    /// Whether Harry is in a room. A map of the streets can have one too, which its snow and rain leave out.
    package var isIndoors: Bool {
        map.area?.isInterior == true || !isUnderSky
            || SnowWalls.shelter(CombatSpace.native(player.position), in: visit?.room ?? 0, of: map.location)
    }
    /// A picture of the disc that takes the place of the world.
    package var picture: StoryPicture? {
        switch script {
        case .picture(let scene): scene.picture
        case .foundMap(let scene): scene.picture
        case .program(let scene): scene.picture
        default: nil
        }
    }

    /// Whether a scene of the map keeps the world out of the picture. The world has no part in the time then.
    var hidesWorld: Bool { if case .program(let scene) = script { scene.hidesWorld } else { false } }

    // MARK: - Arrival

    /// Harry stands in the map, with a save or without anything.
    mutating func startVisit(from save: StorySave?) {
        guard let story = map.story, !isPractice else { return }

        visit = MapVisit(
            story, map: map.location.name, weather: map.climate.weather, enemies: save?.livingEnemies ?? [:])
        if save == nil {
            screen = .black
            screen.start(.reveals)
        }
        meetEnemies(in: save?.condition ?? StoryCondition())
        let situation = situation
        if let first = visit?.pickSong(behind: 0, in: situation), !map.songs.isEmpty {
            storyMusic = StoryMusic(map.location.name, songs: map.songs.map(\.number), first: first)
        }
        if let music = save?.music { storyMusic?.goOn(from: music) }
        settle(isNewMap: true)
    }

    /// Game_PlayerMapPositionSet and Bgm_SongChange for another room of the same map.
    mutating func changeRoom(through door: MapEvent) {
        guard visit != nil else { return }

        let situation = situation
        if let song = visit?.pickSong(behind: door.song, in: situation) { storyMusic?.swap(to: song) }
        if case .room(let entry) = door.target, let weather = entry.weather { visit?.weather = weather }
        settle(isNewMap: false)
        playDoor(map.story?.sounds(of: door.sound).closes)
    }

    /// The enemies of the room come again, as the first update of a demo does it.
    mutating func recallEnemies() {
        visit?.enter()
        encounter?.scene.empty(slots: max(visit?.spawner.rows.count ?? 0, Padlock.slot + 1))
    }

    /// GameBoot_InGameInit for a new map and GameBoot_NpcInit for a room. The enemies of the room wait for Harry, even
    /// close to him.
    private mutating func settle(isNewMap: Bool) {
        visit?.resetCamera()
        if !isNewMap { encounter?.scene.clearBlood() }
        visit?.findRoom(at: player.groundPosition)
        enterProgram(isNewMap: isNewMap)
        recallEnemies()
        startWeather(visit?.weather ?? map.climate.weather, in: visit?.room ?? 0)
        loadSectors()
        look(raw: 0)
        spawnEnemies(isArriving: true)
    }

    // MARK: - Each picture

    /// The part of GameState_InGame_Update after the event of the tick.
    mutating func updateVisit() {
        guard gameOver == nil, !holdsFrames, nextLocation == nil, !hidesWorld, let frame = visit?.frame else { return }

        loadSectors()
        look(raw: frame)
        if script == nil { visit?.findRoom(at: player.groundPosition) }
        removeEnemies()
        directBosses()
        watchPadlock()
        answerCalls()
        tuneRadio()
    }

    /// Game_NpcRoomInitSpawn, behind the steps of Harry and before those of the enemies.
    mutating func admitEnemies() {
        guard gameOver == nil, !holdsFrames, nextLocation == nil, !hidesWorld, visit?.frame != nil else { return }

        spawnEnemies(isArriving: demo?.isFirstUpdate == true)
    }

    private mutating func loadSectors() {
        collision.loaded?.follow(player.groundPosition, heading: player.travelHeading, speed: player.speed)
    }

    /// Map_WorldObjectsUpdate
    private mutating func look(raw: Int) {
        updateProgram(raw: raw)
        visit?.updateEnemies()
        guard let surroundings = visit?.surroundings else { return }

        if collision.surfaces != surroundings.surfaces { collision.surfaces = surroundings.surfaces }
        let burns = events.flags.contains(Self.pitFireFlag)
        pit?.isBurning = burns
        let lamp = pit != nil && burns ? map.lamp : surroundings.lamp
        if let lights = visit?.updateLights() ?? visit?.lights {
            encounter?.scene.light(by: lights, lamp: lamp, isPutOut: surroundings.turnsFlashlightOff)
        }
    }

    // MARK: - Enemies

    private mutating func spawnEnemies(isArriving: Bool) {
        guard encounter != nil, let visit, !visit.bansEnemies else { return }
        guard isArriving || demo?.admitsEnemies != false else { return }

        let difficulty = difficulty.rawValue, harry = player.groundPosition
        let reach = demo.map { _ in DemoReach(harry: harry, camera: camera, isInterior: visit.story.isInterior) }
        let arrivals = self.visit?.spawner.fill(
            around: harry, living: visit.livingEnemies, difficulty: difficulty, isArriving: isArriving
        ) { spawn in
            (StoryEnemyFactory.canMake(spawn) || visit.program.moves(spawn.character))
                && reach?.contains(spawn.position) != false
        }
        arrivals?.forEach { place($0) }
    }

    mutating func place(_ arrival: StorySpawner.Arrival) {
        if visit?.program.moves(arrival.spawn.character) == true {
            let place = arrival.spawn.position
            let actor = visit?.program.bring(arrival.spawn, floor: collision.ground(place) ?? player.position.y)
            visit?.brought[arrival.slot] = actor
            if actor == nil { visit?.spawner.leave(arrival.slot) }
            return
        }
        guard let combatAssets else { return }

        let flags = events.flags
        let factory = StoryEnemyFactory(
            assets: combatAssets, map: map.location.name, collision: collision, player: player,
            difficulty: difficulty, isLaterTown: flags.contains(Self.laterTownFlag),
            hasMetSplitHead: flags.contains(Self.pitFightFlag),
            hasFedWorms: flags.contains(Self.fedWormsFlag))
        encounter?.scene.admit(in: arrival.slot) { factory.make(arrival.spawn, random: &$0) }
    }

    /// Savegame_EnemyStateUpdate, and Game_NpcUpdate for those that are far away.
    private mutating func removeEnemies() {
        guard let visit, let enemies = encounter?.scene.enemies else { return }

        for (slot, row) in visit.spawner.rows.enumerated() where enemies.indices.contains(slot) {
            guard let row else { continue }

            if let actor = visit.brought[slot] {
                removeActor(actor, from: slot)
                continue
            }
            if enemies[slot].isCrossedOff { self.visit?.livingEnemies &= ~(1 << UInt32(row)) }
            guard
                StorySpawner.leaves(enemies[slot], harry: player.groundPosition, isInterior: visit.story.isInterior)
            else { continue }

            self.visit?.spawner.leave(slot)
            encounter?.scene.put(AbsentEnemy(), in: slot)
        }
    }

    /// The functions of the map have taken somebody away, or Harry has gone far from there.
    private mutating func removeActor(_ slot: Int, from place: Int) {
        guard let position = visit?.program.position(ofActor: slot),
            !StorySpawner.leaves(position, isDead: false, harry: player.groundPosition, isInterior: true)
        else {
            visit?.program.remove(actor: slot)
            visit?.brought[place] = nil
            visit?.spawner.leave(place)
            return
        }
    }

    /// The smaller birds that a leader has called.
    private mutating func answerCalls() {
        for leader in encounter?.scene.takeCallers() ?? [] {
            guard let caller = encounter?.scene.enemies[leader] as? AirScreamer,
                let helper = visit?.spawner.call(
                    to: leader, harry: player.groundPosition, character: caller.species.character)
            else { continue }

            place(helper)
        }
    }

    private mutating func tuneRadio() {
        guard let isInterior = visit?.story.isInterior else { return }

        let harry = player.groundPosition, sector = MapArea.sector(at: harry)
        let sources = (encounter?.scene.enemies ?? []).enumerated().compactMap { slot, enemy -> StoryRadio.Source? in
            guard enemy.healthQ12 > 0, !enemy.isSilentOnRadio,
                !isInterior || MapArea.sector(at: enemy.point) == sector
            else { return nil }

            return StoryRadio.Source(
                slot: slot, position: [enemy.position.x, 0, enemy.position.z],
                distance: simd_distance(enemy.point, harry))
        }
        visit?.radio.update(sources, isOn: belongings.isRadioOn, isInterior: isInterior)
    }

    // MARK: - What the map asks

    var situation: MapSituation {
        MapSituation(
            flags: events.flags, items: belongings.inventory(with: encounter?.scene.condition ?? StoryCondition()),
            position: player.groundPosition, difficulty: difficulty.rawValue,
            enemies: visit?.livingEnemies ?? .max)
    }

    /// What the music of the map listens to besides the flags.
    func describe(_ scene: inout MusicScene) {
        guard let visit else { return }

        let place = CombatSpace.native(player.position)
        scene.room = visit.room
        scene.position = place
        scene.allowsFlashlight = visit.lights?.on.allowsFlashlight ?? false
        scene.hasExaminationRoomKey = belongings.has(.examinationRoomKey)
        scene.hasRadioNoise = belongings.isRadioOn && visit.radio.isDisturbed
    }

    // MARK: - Events

    /// Starts what a row asks for. A row that has no answer after all leaves the map.
    mutating func prepare(_ row: MapEvent, of story: MapStory) {
        switch row.target {
        case .movie(let number): prepareMovie(number, of: story)
        case .message(let message): read(story.pages(from: message))
        case .room(let entry): script = .room(RoomChange(entry))
        case .map: script = .map(LoadingShade())
        case .function:
            var situation = situation
            // SysState_EventCallback_Update sets it before the function runs.
            if row.transitionFlags != 0 { situation.flags.insert(row.completeFlag) }
            if let action = story.action(of: row, in: situation) {
                begin(action, of: story)
            } else if let slot = row.slot, story.missingCalls[slot] == nil {
                beginProgram(row, slot: slot)
            }
        case .save(let place): startSaving(at: place)
        case .setFlag, .callback, .cafe: break
        }

        switch script {
        case nil: events.leaveOut()
        case .room, .map: playDoor(story.sounds(of: row.doorSound).opens)
        default: break
        }
    }

    /// SysState_Fmv_Update: the picture has to be black before the movie begins.
    private mutating func prepareMovie(_ number: Int, of story: MapStory) {
        guard let movie = story.movie(number) else { return }

        visit?.movie = movie
        screen.start(.covers)
        script = .movie(ticks: 0)
    }

    private mutating func read(_ pages: [StoryPage]) {
        if !pages.isEmpty { script = .message(MessageScene(pages)) }
    }

    private mutating func begin(_ action: EventAction, of story: MapStory) {
        switch action.scene {
        case let .remark(message, sound, place):
            let pages = story.pages(from: message)
            if !pages.isEmpty { script = .remark(RemarkScene(pages, sound: .init(rawValue: sound), at: place)) }
        case .picture(let scene):
            script = .picture(
                PictureShow(
                    scene, bright: scene.message.map(story.pages) ?? [],
                    dimmed: scene.dimmedMessage.map(story.pages) ?? []))
        case let .item(item, count, flag, message):
            ask(message, for: StoryItem(rawValue: item), count: count, flag: flag, of: story)
        case let .supply(supply, flag):
            ask(supply.message, for: supply.item, count: count(of: supply), flag: flag, of: story)
        case let .paperMap(map, flag, message):
            script = story.question(message).map { .foundMap(PaperMapScene(map, prompt: $0, flag: flag)) }
        }
        guard script != nil else { return }

        action.usedItems.forEach { belongings.use(StoryItem(rawValue: $0)) }
        action.setFlags.forEach { events.setFlag($0) }
        action.clearedFlags.forEach { events.clearFlag($0) }
    }

    /// Event_CommonItemTake: a box of bullets is worth more for those who have earned it, and on EASY.
    private func count(of supply: EventAction.Supply) -> Int {
        guard supply.isAmmunition else { return supply.count }

        let factor = activeOptions.bulletFactor + 1
        return supply.count * (difficulty == .easy ? max(2, factor) : factor)
    }

    private mutating func ask(_ message: Int, for item: StoryItem, count: Int, flag: Int, of story: MapStory) {
        script = story.question(message).map { .item(ItemTakeScene(item, count: count, prompt: $0, flag: flag)) }
    }

    mutating func advance(_ incoming: RemarkScene, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        let isOver = scene.tick(raw: raw, confirm: takeConfirmation())
        if scene.isSounding {
            sceneSounds.append(
                StorySound(
                    cue: scene.sound,
                    mix: CombatMix(
                        storySoundAt: scene.place, trim: trim(of: scene.sound), player: player.position, camera: eye)))
        }
        if isOver { completeEvent() } else { script = .remark(scene) }
    }

    mutating func advance(_ incoming: PictureShow, raw: Int) {
        var scene = incoming
        holdHarry(raw: raw)
        scene.tick(raw: raw, confirm: takeConfirmation(), screen: screen)
        script = .picture(scene)
        for effect in scene.effects {
            switch effect {
            case .fade(let fade, let speed): screen.start(fade, speed: speed)
            case .leave: completeEvent()
            }
        }
    }

    mutating func advance(_ incoming: PaperMapScene, raw: Int) {
        var scene = incoming
        scene.tick(raw: raw, keys: takeTextPresses(), screen: screen)
        script = .foundMap(scene)
        scene.sound.map { playInterface($0) }
        for effect in scene.effects {
            switch effect {
            case .fade(let fade): screen.start(fade)
            case .take:
                belongings.takePaperMap(scene.map)
                events.setFlag(scene.flag)
            case .leave: completeEvent()
            }
        }
    }

    // MARK: - Things

    /// What Harry has taken goes to his pockets, or to his weapons.
    mutating func take(_ item: StoryItem, count: Int) {
        self.count(item)
        if let weapon = item.weapon {
            encounter?.scene.carry(weapon, rounds: count)
        } else if let weapon = item.ammunition {
            encounter?.scene.arms.ammunition.add(count, for: weapon)
        } else {
            belongings.take(item, count: count)
        }
    }

    /// Notes a thing for the results of the game.
    mutating func count(_ item: StoryItem) {
        playthrough.count(item)
        encounter?.scene.arms.rules.blasterColor = playthrough.beam
    }

    // MARK: - Sounds

    /// SD_Call, which plays a door as loud as it is.
    mutating func playDoor(_ cue: StorySounds.Cue?) {
        guard let cue else { return }

        sceneSounds.append(StorySound(cue: cue, mix: CombatMix(attenuation: 0, trim: trim(of: cue))))
    }

    func trim(of cue: StorySounds.Cue) -> Int { map.sounds?.trim(of: cue) ?? cue.trim }
}
