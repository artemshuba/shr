# Mods

![A street in the look of the original, and with Enhanced graphics and all mods](../docs/images/original-enhanced.jpg)

*Left: Original. Right: Enhanced graphics with every mod on, including the separate HD Textures pack.*

A mod adds to the game something that the original does not have. The base game knows none of them and looks like the original without them.

All mods below come with SHR and start off. Switch them under **OPTION → Mods**, or in the quick menu, which the key left of the **1** opens at any moment. The **Enhanced** graphics turn on all of them. A change shows at once.

| Mod | What it does | Where |
| --- | --- | --- |
| [HD Textures](HDTextures/README.md) | Sharper pictures for streets, walls, signs and furniture. Needs a [pack](HDTextures/README.md#install), which is not finished yet | The first streets, the alley, part of the old town, Café 5to2 |
| [Overcast Sky](OvercastSky) | A sky that brightens above the fog, lights the streets and reflects in the road. Needs Enhanced lighting | The streets of the town |
| [Leaves and Litter](LeavesAndLitter) | Leaves, twigs, papers and dirt along the curbs. Harry and the monsters brush them aside | The streets of the town |
| [Wind](Wind) | Gusts that carry leaves, litter and snow, also into the café through its broken windows | The streets of the town, Café 5to2 |
| [Bullet Impacts](BulletImpacts) | Dust, sparks and splinters where a bullet misses, and marks that stay | Wherever Harry can fight |
| [Muzzle Flash & Smoke](MuzzleFlashAndSmoke) | Flames and drifting smoke in place of the sprites of the guns | Wherever Harry can fight |
| [Blood Spray](BloodSpray) | Drops that fly along the hit in place of the sprites | Wherever Harry can fight |
| [Grounded Feet](GroundedFeet) | Harry's boots stay on the floor instead of sliding and floating | Everywhere |
| [Clean Loading Screen](CleanLoadingScreen) | Takes away the trail behind Harry while a game loads | The loading screen |
| [Café Light](CafeLight) | Cold daylight through the shop front. Has no switch and belongs to Enhanced lighting | Café 5to2 |

None of them changes damage, timing or anything else in the rules of the game. [Playing SHR](../docs/PLAYING.md#controls-and-graphics) describes each in more detail.

## Write a mod

A mod is ordinary Swift, compiled into the game. SHR loads no code from outside: only the pictures of HD Textures come as a separate pack.

1. Create a folder here with a type that conforms to `StreetMod`, `RoomMod` or `LoadingMod`.
2. Add it to [EnabledMods](EnabledMods.swift), and its shaders and other resources to [Package.swift](../Package.swift).
3. Put its tests in `Tests/ModsTests`.

[Clean Loading Screen](CleanLoadingScreen/CleanLoadingScreen.swift) is the shortest example, [Leaves and Litter](LeavesAndLitter/LeavesAndLitter.swift) a larger one. The [architecture](../docs/ARCHITECTURE.md#mods) describes what a mod can change. To build SHR without a mod, remove its line from EnabledMods.

- Keep the look, rules and tuning of a mod in its folder. The base game never names a mod or checks for one.
- If the extension points are not enough, extend them in general terms instead of patching the game for one mod.
- Without mods the game has to behave and look as before. Add a test for that.
- Keep the pictures of HD Textures out of commits here.
