# Playing SHR

What to try in each scene and how to control it. The [README](../README.md) covers building and choosing a disc, the [port notes](SH1_PORT_NOTES.md) how the scenes are reproduced.

## Start and main menu

SHR starts as the disc does: the warning, two logos, the first movie and the main menu. A key or a button ends the warning or a logo at once. With **REBUILD Options → Quick Logo Skip** off, it is as in the original: the warning stays for as long as the console takes to load, and a logo goes away only once the whole of it is there, and slowly. **Space** or **Return**, or Start on a controller, skips a movie before the main menu.

- **START** asks for the difficulty and begins a new game with the movie in the car. While a new game or a saved one loads, Harry runs through the dark, as in the original.
- **LOAD** appears once there is a saved game and opens the list of saves.
- **CONTINUE** appears once there is a saved game or an autosave of this session. It goes on from the autosave, otherwise from the latest save.
- **OPTION** opens the [options](#options).

The arrow keys choose, **Return** confirms and **Esc** goes back. If nobody presses anything for 29 seconds, the first movie plays again. When Harry dies in the story, the game goes back to this menu, as the original does. **Main Menu** in the [REBUILD Options](#options) opens it at any time. On a controller, hold Create and Options (View and Menu) for two seconds, or press Options, Triangle and Square (Menu, Y and X) together.

Launching with `--cafe`, `--town`, `--map 1_01` or `--combat` goes straight to that place, without the menu.

## Crash site

A new game begins at **Crash site**, immediately after the wake-up movie. The opening lasts about 20 seconds. During the walk and dialogue, **Space** returns control at Harry’s current position. Loading and the final one-second wait ignore skip. **Restart Scene** on the [Developer page](#developer-page) replays the scene. The street includes the wreck behind Harry and the garage alley. **Free Camera** on the same page ends the sequence to explore.

Walk straight ahead from the wreck to hear the distant footsteps. Harry stops, turns, speaks and runs toward the intersection. **Return** activates the alternate facing trigger at map point 5. Restarting the scene in Harry mode resets the flags.

**Space** during the movie skips just the video. During the scripted approach or sighting it fast-forwards to the end of the encounter.

Follow Cheryl across the intersection. Both entrance sequences lead to the garage alley. If Harry strays, **Return** acknowledges the reminder and he turns back. **Space** fast-forwards the current scripted movement. After the camera moves behind Harry, run down the alley and turn left at the wall. The [pursuit](../Sources/SH1/SH1Game/CherylPursuit.swift) ends at the gate. Press **Return** in front of it to go through.

Three alley rooms follow. **Return** opens doors, tries locked ones, looks at things and turns message pages. **Space** and **Esc** turn them too, and pages run through as long as **Space** is down. Going back through a door can lead somewhere else, as in the original. It grows dark on the way and starts to rain. In the second room Harry stops, notices the darkness and lights his lighter, which he carries from then on. In the courtyard at the end the nightmare begins. Harry has no weapon there and cannot win: after his fall the story goes on in the café.

## Café and Old Silent Hill

After the nightmare Harry wakes up in the café. **Return** takes things and answers a question. The keys that walk forward and back choose the answer. **Return** or **Space** gives it, and **Escape** says no. The number keys and the brackets draw a weapon that Harry carries. The same key puts it away, and **R** reloads it. An empty one stays in his hand and clicks. Take the knife and the map before you try the door. If Harry dies, the main menu opens, and **CONTINUE** goes on from the last autosave. After the fight the notebook on the counter saves the game.

Choose **Café 5to2** in the [list of locations](#developer-page) or launch with `--cafe` to start with the movie of Harry waking up and the talk with Cybil. **Space** skips each of them. Choose **Old Silent Hill** or launch with `--town` to walk through the whole old town. The town has the fog and snow of the crash site, and the same graphics options.

## All other maps

**Locations** on the [Developer page](#developer-page) lists the maps of every chapter with a name and the numbers of the file. The names are those of SHR, because the disc only names the save places. `--map 1_01` starts at the first map of the school, by the numbers of its file on the disc. Harry comes in through the first entrance with a flashlight, the radio, the knife and the handgun.

Doors lead to other rooms and maps, messages and pictures can be read, things can be taken, and the enemies of the map are there. Cutscenes, riddles and save places work as in the story. A map that you open this way starts without what Harry would have done before, so some doors and scenes wait for an item or an event of an earlier map. The [list of what is missing](SH1_UNPORTED.md) has no open entries at the moment. It cannot tell whether everything behaves like the original, see the [port audit](SH1_PORT_AUDIT.md) for that.

## Inventory, map and saves

The three screens of the original work in every map of the story. The world stops while one is open.

- **I** or **Tab** opens the inventory. The arrow keys, or W, A, S and D, choose. **Return** or **Space** confirms, **Esc** goes back. Harry equips and reloads weapons here, uses medicine and keys, looks at things and switches the flashlight and the radio. **Command** shows what he can do with the thing in the middle.
- **M** opens the paper map, once Harry has it and there is light. **Return** shows a part of it larger, and the arrow keys move it. In the whole view they change the floor of a building. **Q** and **E** hide Harry's arrow. He marks what he has found.
- **Option** opens the [options](#options).
- A notebook, a bench or another save place opens the list of saves. The original writes to a memory card. SHR keeps one card in `~/Library/Application Support/SHR/MemoryCard.json`, so the second slot is always empty. If the file cannot be read, SHR leaves it alone and says so.
- After the credits the results of the game show. **Return** leads to the question whether to save. The save, "Next fear", starts a new game in the café on the next difficulty, with things that the first game does not have. Then the main menu comes back.
- **Load Game** in the [REBUILD Options](#options) opens the same list to go on from a save. It is the list behind **LOAD** in the main menu.

## Options

The options look and work as in the original. The main menu and the inventory open them. **O** opens them during the game, and so does a button of the controller that **Controller Config** gives to OPTION. The arrow keys choose and change, **Return** confirms and **Esc** goes back. **Q** or **E** turns to the extra options.

- **Brightness Level**, **Screen Position**, **Vibration**, **Auto Load**, **Sound** and the two volumes do what they do in the original. With **Auto Load** the newest save goes on right after the logos. As in the original, the music takes the volume of the effects while the line stands on **SE Volume**, and keeps it until the line comes back to **BGM Volume**.
- **Controller Config** has the three types of the original and gives single actions other buttons.
- **Language** changes the texts of the game to English, German, French, Italian or Spanish. The original allows that only in the main menu.
- The extra options change how a weapon is readied, the color of the blood, the view button, the directions while walking backward, walking and running, and aiming. Two more appear with the rewards of a finished game. One of them is **View Mode**: with **Self View** the view button looks through Harry's eyes.

Two entries stand below those of the original:

- **REBUILD Options** has what only SHR can do: graphics and their details, the sound field, movement, camera look, the pad layout, the field of view, the frame rate and the disc image. During a game it also loads a save and goes back to the main menu.
- **Mods** switches each mod on or off, and installs the texture pack for HD Textures.

The menu bar of macOS has none of these. SHR remembers all options.

### Quick menu

The key left of the **1**, usually **~**, opens one list with everything at any moment, also over the logos and the main menu. It has the graphics, the mods, what is on REBUILD Options, the options of the original and, with `--developer`, the locations and the tools. The game stays in sight and waits, so a change shows at once. Only while something loads the menu stays closed.

- **Type** a part of a name to find it: `blo` for Blood, `2_0` or `school` for a location, `fog` for the fog. A value finds its setting too. The letters work with every keyboard layout. **Delete** takes a letter back.
- **Up** and **Down** choose. **Return** or **Right** turns a value, and **Left** turns it back. **Return** also opens a location or starts what the line names, and closes the menu.
- **Recent**, at the top, has the last settings and places. So **~** and **Return** turn the last one again.
- **Tab** jumps to the next section, and **Shift-Tab** to the one before.
- **~** or **Esc** closes the menu.

On a controller, L3 and R3 together open and close it. The D-pad or the left stick chooses, A or Cross confirms, B or Circle closes, and LB and RB jump between the sections. There is no search.

**Controller Config**, **Screen Position** and **Language** are only in the [options](#options).

### Developer page

With `--developer`, which the **SHR macOS** scheme turns on, **REBUILD Options** ends with a link to the **Developer** page. It has the list of **Locations**, the [Combat Test](#combat-test), **Free Camera**, **Restart Scene** and **Save Frame**, which saves a 1280 × 800 PNG without overlays.

## Controls and graphics

Every location starts in **Harry** mode. In **Old Silent Hill** Harry starts on the sidewalk outside the café. The controls follow physical key positions across keyboard layouts.

- W and S move forward and backward relative to Harry. A and D turn him. Steering reverses while backing up.
- Hold Shift to run forward or sideways. Q and E sidestep. Press Q and E together to turn around.
- Hold **F** to look ahead in tracking shots. Drag to look around, as far as [**Camera Look**](#camera-look) allows. Fixed shots next to the counter and radio keep their authored angles when F is held.
- **Esc**, or Start on a controller, pauses. As in the original, the word PAUSED blinks over the picture until the same button goes on. In a menu Esc goes back.
- **Free Camera** on the [Developer page](#developer-page) flies with WASD, Q/E for down/up and drag to turn. **Esc** or **O** returns to Harry, who stands where he was.
- **REBUILD Options → Graphics** chooses between **Original** and **Enhanced**. ⌘1 and ⌘2 do the same at any time. Both set every graphics option at once, so the two looks can be compared with one key. The last choice also applies to other locations and later launches. Each option below can still be changed on its own. The line then reads **Custom** until all options match a preset again. Fog, lighting, shadows and the looks of the street are under **Graphics Details**, the others under **Mods**. The Enhanced preset turns on everything the location has: Layered fog, Enhanced lighting with soft shadows, and all mods that work there. The line at the bottom of the **Mods** page says what the selected mod does, and why it is gray if it is.
- **Fog** defaults to **Original**. Choose **Layered** for drifting fog or **Off** to disable it. Both are there wherever a location has fog, and only the arenas of Combat Test have none. Layered shows where the original light has fog, so in Original lighting it goes away while the flashlight is on. Rooms by day have the fog of the original in Original lighting. Enhanced keeps about two thirds of it there and leaves the drifting clouds outside, so Layered looks like Original in them. The café keeps a faint haze of its own. **Field of View** adjusts the lens during gameplay. **Restart Scene** resets the viewpoint and keeps the graphics options. In Harry mode it also returns Harry to the starting point.
- **Lighting** defaults to **Original**. Choose **Enhanced** for Atomic materials, shadows, lighting and distance fog. It works in every location. Most of them have the light of the streets so far, which nobody has adjusted to their rooms yet. In dark rooms, also in the mall, the flashlight is about as wide and bright as in the original, and it is black behind Harry. In Café 5to2 it lets cold daylight in through the shop front. The basic Fog option then reads **Distance**. Layered adds drifting patches and Off still disables haze. Blood spray fades out smoothly. Combat Test also offers **Dynamic**, which adds shadows, character shading and muzzle flashes to the PS1 look.
- **Shadows** chooses **Soft** (default) or **Hard** edges for Enhanced and Dynamic.
- **HD Textures** needs a [texture pack](../Mods/HDTextures/README.md), which is not part of SHR. **Install Texture Pack** on the same page takes its zip. Without a pack the switch is gray. It works without moving the camera, in every lighting mode, and starts off. It shows sharper pictures for the streets of the first map and part of the old town, the alley, and the room and things of Café 5to2. Lettering that a repaint would change stays as on the disc, and so do Harry and everyone else. The pictures are AI-generated repaints of the disc. A surface without its picture stays as on the disc. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Overcast Sky** works in the streets of the town (Crash site, Old Silent Hill, and the maps 2-2 and 5-1), is off by default and works with Enhanced lighting. It comes from a [mod](ARCHITECTURE.md#mods). The sky brightens above the fog, lights the street and reflects in the road. **Save Frame** does not include the bright sky yet, only its light on the street.
- **Bullet Impacts** works wherever Harry can fight and starts off. Bullets that miss then raise dust and chips from walls and roads, sparks from metal and splinters from trees, and leave marks. Beyond 512 marks, the oldest shrink away. The original shows nothing there. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Muzzle Flash & Smoke** works wherever Harry can fight, indoors too, and starts off. It replaces the flash and the smoke of the guns. Each flame has a shape of its own. The smoke shoots out along the barrel, slows down, spreads and thins out within one to three seconds. A wall stops it, and it billows back. It takes the light of the place, the flashlight and the flash, and drifts with the Wind option. The chainsaw and the drill smoke the same way. Damage, sounds and timing stay those of the original. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Blood Spray** works wherever Harry can fight, indoors too, and starts off. It replaces the sprites that spread from a hit, on Harry and on every monster. A bullet throws blood out of both sides of the body along its way, a blade or a bite throws it away from the body. A splash tears apart within half a second, and loose drops fall to the ground. The rifle does it with the most force, and a saw keeps it going. The blood keeps the colors of each monster, takes the light of the place and the flashlight, and fades into the fog. The stains and pools on the ground, damage, sounds and timing stay those of the original. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Leaves and Litter** works in the streets of the town and starts off. Leaves, both green and withered, and twigs gather under the trees and along the curbs, with dirt in the gutters and a few newspapers and notes from the game's own pictures. Harry and the enemies brush the leaves aside as they walk. None of it lies inside houses. The original streets are bare. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Wind** works in the streets of the town and starts off. A light breeze blows in puffs, with a stronger gust now and then. It takes single leaves from the trees, and with Leaves and Litter the loose ones on the ground tremble, creep and skip along until a curb stops them. Most of the litter stays. Falling snow drifts with the wind, and flakes on the ground stay where they landed. The wind has no effect on Harry, the enemies, the rain or the fog. In the original the air never moves. In Café 5to2 it needs Enhanced lighting and lets a little snow blow in after the Air Screamer has broken the windows. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Grounded Feet** works in every location and starts off. While Harry stands, his boots stay in place and his breathing is smooth. When he walks, runs or turns, the boot that carries him touches the floor. In the original his feet drift a little and he hangs up to 5 cm over the floor, which shows once he has a shadow. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Clean Loading Screen** starts off. While a game loads, Harry then runs without the trail that the original leaves behind him. This option comes from a [mod](ARCHITECTURE.md#mods).
- **Quick Logo Skip** lets a key or a button end the warning or a logo at once while SHR starts. It is on by default and counts from the next start.
- **Show FPS** toggles the smoothed Metal frame completion rate. It starts hidden and only appears during continuous rendering.
- **Sound Field** switches the sound at any moment, apart from the graphics. The choice is kept for later launches and starts with Original. **Original** plays left and right as the PlayStation mixes them. **Enhanced** plays steps, enemies, weapons, doors and other sounds with a place from where they are around the camera, so headphones also tell front from back and above from below. How loud they are at a distance, the music and the reverb stay those of the original.

Wherever the road of Old Silent Hill is on the map, **Graphics Details → Asphalt** switches the road without moving the camera. It is part of HD Textures, and a look other than Original turns that on. **Original** shows the texture of the disc in every lighting mode. **Upscaled** shows the sharper picture of the road. **Layered** adds larger areas of wear, cracks and a view-dependent damp sheen to the texture of the disc. Under **Enhanced** lighting, Upscaled and Layered look as they do in Dynamic, and the line also has **Physical**. The other lighting modes show the original texture in its place. The line appears only with the texture pack. Each [street material](../Mods/HDTextures/MATERIALS.md) with a valid picture gets its own line.

In **Café 5to2**, HD Textures takes the best that the pack has for each surface: a picture of its own, a pattern drawn for its page, or one of the four patterns for tiles, wood, upholstery and laminate.

### Movement

**REBUILD Options → Movement** applies to the keyboard and the controller. SHR remembers the choice.

- **Original** is the default. Up walks forward, left and right turn Harry.
- **By Camera** sends Harry where the direction points on screen. A steady direction keeps a straight line while the camera swings behind him, also through a camera cut. A diagonal bends his path. Release the direction or change it to steer by the new view. The left stick then responds from a quarter of its travel.

With a weapon ready, Harry returns to the original controls, so that left and right still switch targets. The target lock of the modern controller layout is the exception. Sidesteps and the quick turn work in both styles. The jump back needs the original style.

The left stick of the modern controller layout goes further. Harry turns faster, the camera swings behind him slowly, so he runs across the screen instead of turning in its middle, and throwing the stick to the other side does not stop him. With a weapon ready and no enemy to aim at, the stick still leads him where it points. Pulling the stick back walks him backward without turning, and with a locked enemy always away from it. At a run he turns around instead. As in the original, the rifle, hammer, katana and rock drill hold him in place while aimed.

### Camera look

**REBUILD Options → Camera Look** sets how far the right stick and the mouse move the camera. SHR remembers the choice.

- **Limited** is the default. The camera turns up to 25° to the side and 12° up or down, and returns when you let go. While looking ahead the range grows to 60° and 25°, like the search view of Silent Hill 2 and 3.
- **Original** leaves the camera alone. Only the look ahead changes the shot.
- **Free** orbits Harry outdoors and pans inside the café. The view returns to the automatic shot during movement.

### Controller

Connect an Xbox, PlayStation or other controller that macOS supports, before or during play. SHR follows the one used last. Keyboard and controller work together. Choose the buttons in **REBUILD Options → Pad Layout**. SHR remembers the choice.

**Original** is the default and follows the first PAL preset by position.

| Xbox | PlayStation | Action |
| --- | --- | --- |
| Left stick or D-pad | Left stick or D-pad | Walk and turn. The stick also sets the speed of walking, running and turning, as in the original |
| A | Cross | Act and answer prompts. In Combat Test, attack |
| X | Square | Hold to run |
| RT | R2 | Hold to aim |
| LT | L2 | Hold to look ahead |
| LB / RB | L1 / R1 | Sidestep. Press both to turn around |
| Menu | Options | Skip a scene, otherwise pause. After a finished fight, restart it |
| View | Create | Inventory |
| Y | Triangle | Paper map |
| Right stick | Right stick | Move the camera, like dragging the mouse |
| View / RS click | Create / R3 | Next / previous weapon in Combat Test |
| LS click | L3 | Reload in Combat Test |

In a menu the D-pad or the left stick chooses, A or Cross confirms, and B, X or Y goes back. LB and RB hide Harry on the map. B, or Circle, switches the flashlight in the dark, as in the original.

**Modern** aims and attacks with the triggers and leaves the right thumb on the camera while running.

| Xbox | PlayStation | Action |
| --- | --- | --- |
| Left stick | Left stick | Walk and turn, as in the original layout |
| Right stick | Right stick | Move the camera. While locked on, flick left or right to switch targets |
| LT / RT | L2 / R2 | Hold to aim and lock on / attack |
| A | Cross | Act and answer prompts |
| B | Circle | Hold to run. With LB, RB or the stick pulled back, dodge |
| X | Square | Reload in Combat Test |
| LS click | L3 | Run until the stick returns to the center or is pulled back. Click again to walk |
| RS click | R3 | Hold to look ahead |
| LB / RB | L1 / R1 | Sidestep. Press both to turn around |
| D-pad left / right | D-pad left / right | Previous / next weapon in Combat Test |
| View | Create | Inventory |
| D-pad up | D-pad up | Paper map |
| Menu | Options | Skip a scene, otherwise pause. After a finished fight, restart it |

Holding LT locks on to an enemy within 10 m, on any side of Harry. He turns to it and keeps facing it, also with a melee weapon. A close enemy near his facing comes first. The lock ends beyond 12 m. When the target dies, the lock moves on to the next one. The left stick then steps toward the enemy, away from it or around it. The rifle, hammer, katana and rock drill still hold Harry in place. There is no marker on the target. The keyboard keeps the original aim in both layouts.

With this layout Harry also changes between walking and running at once. The original waits for the right moment of the stride, up to half a second.

Y, or Triangle, switches the flashlight in the dark. In a menu the D-pad or the left stick chooses, A or Cross confirms, and B or Circle goes back.

In both layouts the right stick, weapon switching and reload buttons are additions. The original dead zone covers half of the stick's travel. The controller vibrates as in the original, as long as it is the device in use. **Vibration** in the options turns that off.

## Combat Test

Open **Combat Test** on the [Developer page](#developer-page) and choose an enemy under **Start Against**, or enable `--combat` in the macOS scheme. This uses the crash site after OPEN with two Groaners, no story triggers and no movie. They engage when Harry readies a weapon or approaches within four metres. The story remains the default. **Crash site** in the list of locations starts the prologue again.

**Start Against** begins the fight at once. Choose **Air Screamer (Ground)**, **(Hover)** or **(Glide)** to start with one enemy already pursuing Harry. Each starts in a different stance and can change tactics after contact. Try the steel pipe against a hovering target or raise the rifle before a diving attack. **Restart Scene** keeps the chosen opponent.

Choose **Hanged Scratcher (Ceiling)** or **(Ground)** on the same page to start two metres from one sewer enemy. The ceiling preset starts upside down at the original 3.6 m height. Try the handgun to stagger it or the rifle to bring it down. The practice street skips sewer-specific entrances and drop zones. Damage can still force a drop.

Choose **Rompers** for a pair that jumps at Harry and pins him to the ground. Press direction, aim, run or attack keys repeatedly to break free.

Choose **Stalkers** for a pair of shadows that slash at Harry and hold on to his legs. The same keys break him free. **Mumblers** fight the same way, but they are solid and their bodies stay on the street.

Choose **Wormheads** or **Night Flutter** for the dark relatives of the Groaner and the Air Screamer. Wormheads notice Harry from farther away and are as fast as the Groaners later in the game, whatever **Later Town Speed** says. A Night Flutter can take more damage and has other cries. In the fog both stay dark.

Choose **Puppet Nurses** for a pair from the hospital. When one has company within four metres, she grabs Harry while the other slashes. Press direction, aim, run or attack keys repeatedly to break free. The **Puppet Doctor** comes alone, hits harder and has nobody to hold Harry for. A fallen puppet stays dangerous until a second hit. It bleeds once Harry aims elsewhere.

Choose **Larval Stalkers** for a pair of small shadows from the school. They are harmless, and nothing can hit them. Stand still and they come closer. Run at them and they flee with a cry, stumble and at last fade away. The original only shows them in the dark, so try them at night.

Choose **Bloodsuckers** for three worms on one spot, from the hospital’s storeroom. No weapon can kill them, and in the original only a pack of blood keeps them busy. **Hungry** worms lash about when Harry comes within 2.5 m, and a bite throws him back. **Blood Pack** starts as they get the blood, **Fed** when they already have it. Then they leave Harry alone unless he touches them.

Choose **Split Head** to fight the first boss in the boiler room under the school, or launch with `--boiler-room`. It circles, rams Harry with its body and roars. After enough hits its head opens. Shoot into the open jaws, which hurts it far more, but stay out of their reach: a bite kills Harry at once, whatever health he has. The scenes before and after the fight are not there. The room has its own light, so **Time** and the flashlight have no effect. **Enhanced** lighting works here too: the fire gets flames and embers made in code, lights the room together with the lamp, and both throw shadows. There is no Dynamic lighting or fog for it. Any other opponent takes Harry back to the street.

Choose **Twinfeeler** to fight the giant larva in the hall under the mall, or launch with `--mall`. It waits under the floor, comes up near Harry, spits acid and crawls after him. Then it digs itself in again. No weapon reaches it down there, so shoot while it is up, and step out of the way of the acid. The scenes before and after the fight are not there. The hall is always dark, so **Time** has no effect, but the flashlight does. **Enhanced** lighting works here too, Dynamic lighting and fog modes do not.

Choose **Floatstinger** to fight the giant moth on the roof over the mall, or launch with `--roof`. It circles above Harry, spits acid and comes down to sting him with its tail. It turns slowly, so keep moving and shoot from the side or from behind. The end of the fight has its scene. The one before it is not there. The roof is always dark, so **Time** has no effect, but the flashlight does. **Enhanced** lighting works here too, Dynamic lighting and fog modes do not.

Choose **Monster Cybil** to fight Cybil under the parasite on the merry-go-round, or launch with `--carousel`. She shoots from afar, hits with the pistol up close, and rides a horse when Harry does not see her, while the floor turns under him. After ten shots or half of her health she throws the pistol away. From then on the merry-go-round turns fast and she goes for his neck. Tap the buttons to get out of her hands, or to get up after a shot. Her end has its movie and its scene. You can also save her: get within 0.7 m of her, open the inventory with **I**, or **View** or **Create** on a controller, and use the red liquid, with the pistol in her hand or without it. That end has its own scene. **Space** skips each of them, and **Return** shows a whole line of the talk and then turns it. The scenes before the fight are not there. The tent is always dark, so **Time** has no effect, but the flashlight does. **Enhanced** lighting works here too, Dynamic lighting and fog modes do not.

Choose **Monster Incubator** to fight the woman in white in the last room of the game, or launch with `--incubator`. She hangs in a ball of light, and a wave throws back everyone who comes close. Lightning gathers around her and strikes at the place where Harry is going, so keep moving, change direction and shoot in between. The fight ends early if Harry has no rounds left: then she dies after a while by herself. Her death has its scene, which nobody can skip, and two movies. **Space** skips each of them. Harry then stays in the empty room. The scene before the fight is not there. The room has its own light, so **Time** and the flashlight have no effect. **Enhanced** lighting works here too, Dynamic lighting and fog modes do not.

Choose **Incubus** to fight the last boss of the good endings in the same room, or launch with `--incubus`. It hovers over the middle, turns after Harry and strikes at him with lightning. It takes far more damage while it strikes. If Harry has no rounds left, it dies after a while by itself. Its death, a movie, the escape with the baby and two more movies follow. Nobody can skip the scenes, and **Space** skips each movie. Harry then stays in the empty room. The scene before the fight, the credits and the results are not there. **Time**, the flashlight and the fog modes have no effect, as in the fight with the Monster Incubator. **Enhanced** lighting works here too.

Choose **Creepers** to face a pair three metres ahead. Watch them take turns attacking Harry’s feet, or try a handgun and finish a downed enemy from within 0.65 m.

- **1 / 2 / 3 / 4** equip the handgun, shotgun, steel pipe or hunting rifle. The rifle braces Harry in place while aiming. Release **Z** to walk or sidestep. Each of these guns keeps its magazine when holstered.
- **[** and **]** switch to the previous or next weapon.
- **5 / 6 / 7 / 8** equip the kitchen knife, hammer, axe or katana. The hammer and katana also brace Harry while ready. A katana tap lunges immediately. A held strike lunges later.
- **9** equips the Hyper Blaster. Aim to see its beam. It needs no reloads. **Hyper Blaster** on the Combat Test page selects red (standard), yellow (triple damage) or green (variable high damage). This practice setting substitutes for the completed-game bonuses.
- **0** equips the chainsaw. **-** equips the rock drill. Hold **Z** to start the motor. The timer runs for 60 game seconds, even after lowering the tool. Raise it again for a warm start. After it stops, release **Z** and raise it again. Equipping another weapon stops the motor. The test uses the starter cord and Blaster beam from later maps. The opening story keeps its original callbacks.
- With the chainsaw, tap or hold **Space** to swing, or tap twice to chain attacks. With the drill, hold **W** or **S** as you press **Space** to thrust up or down. Leave both directions released to thrust straight ahead.
- Hold **Z** with a gun to acquire a visible dog within 10 m and about 50° either side of Harry’s facing in daylight. A melee weapon selects a target when the swing begins. Holding aim steadies the handgun and rifle over two seconds. A lock does not guarantee a hit. **Space** readies and attacks, including on a quick tap. While locked on, tap **A / D** to switch left or right. Holding a direction requests another switch once the animation ends. With the PAL defaults, Harry can shift his aim while keeping his feet planted. A queued shot waits for the switch and the transition into the firing animation. Without a lock, **A / D** turn Harry.
- Hold **F** to look ahead along Harry’s facing. A nearby enemy shortens the look-ahead distance and changes its height. An upright enemy takes priority over a fallen one unless Harry is aiming at the fallen enemy.
- Hold **Space** to keep firing or use a heavy melee swing. The fourth consecutive input sample selects the heavy swing. To chain a second strike, release **Space** briefly and tap it again during the first light swing. Very short taps between samples still count.
- A fallen enemy can still be alive. Stand close, release **Z** and tap **Space** to kick or hold it to stomp. A bite can interrupt Harry’s attack. The opening map doubles incoming damage.
- Raising a gun tops up the magazine. When it empties while aiming, the next attack starts a reload. **R** also starts it manually. A bite before the transfer cancels the reload without spending reserve rounds.
- **Difficulty** is **Easy**, **Normal** (default) or **Hard**. Like the other rules on the page, it holds from the next fight or restart on. Difficulty changes Groaner health, speed and the delay before another jump. The crash site doubles incoming damage on all three. **Later Town Speed** simulates event 134 on Easy and Normal. **Auto Aiming** of the extra options defaults to on. **Restart Scene** keeps these choices during practice.
- **Time** switches between **Day** (default) and **Night**. At night the street is as dark as the game's dark street maps, and Harry carries his flashlight. **L** turns it on and off. With the light off, most enemies notice him from closer by, and he only finds a target within 3 m instead of 10. A shot lights the street for a moment. All graphics options work at night. With **Dynamic** and **Enhanced** lighting, the flashlight comes on at once instead of fading in and casts shadows, except of Harry himself, and only the snow in its beam is bright. Enhanced adds a dark blue sky and keeps the fog of the day in its light, so that you see about as far as in the original. It also draws the frame with finer colors, day and night, so that the dark fog has no blotches. **Restart Scene** keeps the time.
- **Unlimited Ammo** is on by default. Switch it off for one spare magazine per gun (15 handgun rounds, 6 shotgun shells or 6 rifle rounds). An empty trigger clicks. **Restart Scene** resets health, ammo and enemies while preserving this setting. Free Camera suspends combat.

Groaners check sight and noise, steer around obstacles and can slow to a walk after losing Harry. A light hit can leave a jumping Groaner able to bite. Harry and the dogs can slide along walls or pin each other against them. Combat movement uses the disc’s collision surfaces, including slopes and curbs. On the crash-site map running tops out at 4 m/s. Hold **Shift + S** to jump back with the weapon lowered. After a long run Harry can stumble into a tall wall or brake at a low one. Footsteps change with the surface under Harry and affect how easily Groaners hear him. After sustained running or below 30 HP, Harry catches his breath when idle. As in the original, nothing on the screen shows health or ammunition. The [combat parity register](SH1_COMBAT_PARITY.md) lists open differences by priority. The [audit](SH1_PORT_AUDIT.md#combat-test) records the source evidence.
