# Street materials of HD Textures

The other looks of the road come from the [HDTextures](HDTextures.swift) [mod](../../docs/ARCHITECTURE.md#mods). The base game only knows the texture of the disc.

The switch **HD Textures** shows the surfaces in the look of their preset. **Graphics Details → Asphalt** in the options offers what the local files allow:

| Look | What it shows | Needs in `Streets` |
| --- | --- | --- |
| Original | The texture of the disc, in every lighting mode | Nothing |
| Upscaled | The same picture in a higher resolution, or the original with fine grain if there is no such picture | `Asphalt.png`, and `Asphalt-Upscaled.png` for the picture |
| Layered | Grain, cracks and damp patches over the original | `Asphalt.png` |
| Physical | An Atomic material with relief and reflections. Only with Enhanced lighting | `Asphalt.png` and the four baked maps |

Without `Asphalt.png`, the menu has no Asphalt entry.

Crash site, Old Silent Hill and Combat Test share one material table, because the road of all of them is THR0001F, palette 4. The original TIM supplies the UVs, transparency and default color. The optional maps add detail in metres, so the pattern continues across sector boundaries. The café has [pictures](CafeArtwork.swift) of its own.

## Add a material without rebuilding

1. Put a square grayscale detail image named `Stone.png` in the folder `Streets` of the [pack](README.md#the-pack).
2. Copy the bundled [Opening.json](Materials/Opening.json) source into that folder. The local table replaces the whole list. Keep the existing asphalt row and add the following object to the array for the sidewalk.

```json
{"page": "THR0001F", "palette": 0, "material": "Stone"}
```

3. Save the following definition as `Stone.json` in the same folder.

```json
{
    "sheet": "Stone.png",
    "projection": "xz",
    "detailMeters": 2,
    "midpoint": 112,
    "strength": 1.0
}
```

4. Leave the location and return to it. Choose **Upscaled** in the line **Stone** of the **Graphics Details**. Asphalt has a separate switch. A material name shared across several assignments controls them together. Reloading a location resets the switches to Original.

Each definition is resolved locally, then from the app if absent. For example, copy [Asphalt.json](Materials/Asphalt.json) alone to adjust the existing material. Remove local JSON overrides to recover the bundled definitions. A missing or invalid sheet leaves its surfaces original. An unreadable table disables all street enhancements for that load. The app only compiles its own bundled shaders.

## Data conventions

- `page` omits the BG directory and TIM extension. `palette` is the zero-based CLUT row. Each pair can be assigned once. The first valid assignment takes precedence.
- `sheet` is a PNG filename. Use one square of 64 to 2048 pixels per side. To offer **Layered**, include the full `wear` object from the asphalt example and supply two equal squares side by side, detail on the left and wear on the right. The loader trims two pixels around each square. It reads the green channel as numeric data.
- `projection` selects `xz` for floors or `xy` or `yz` for walls. `detailMeters`, `wear.meters` and `wear.moistureMeters` set separate periods. `midpoint` is the neutral sample from 0 to 255. Choose a value near the mean to preserve overall brightness.
- `strength` controls fine contrast. `protectedStrength` controls it in masked areas. In the assignment, `protectHighlights` fades wear between two green-channel values in the range 0 to 1. `protectedDiscs` accepts up to two circular masks. Each entry gives center U, center V, inner radius and outer radius in page pixels. Asphalt uses these masks for the painted line and manhole covers.
- In Original and Dynamic, the wear map drives larger changes in tint, dark cracks and an approximate sky sheen. `reliefStrength` controls slope contrast. The shader does not displace UVs or perturb the normals used for scene lighting.

## Restore a region of a palette

The optional `upscaledRegion` on an assignment gives left, top, width and height in original page texels. These values must align to the 32 × 32 cells of the TIM. Add an opaque RGB sheet named `<material>-Upscaled.png` next to the material's existing detail sheet. Keep the cells in page order and use a uniform power-of-two scale from 1 to 32, at most 4096 pixels per side. The original page still defines transparency. Missing or incorrectly sized repaints leave the previous Upscaled detail in place.

The look **Upscaled** of **Asphalt** uses `Asphalt-Upscaled.png` for the top-right quadrant of THR0001F, palette 4. A 1024 × 1024 sheet restores the 128 × 128 region at 8×. Check the rings of both covers, the worn paint across one of them and the dirty edge by the sidewalk. The original atlas supplies color outside the rectangle. Layered and Physical keep their own maps.

The cells of a page meet in many combinations on the street, and the disc paints the dirt at their edges to fit. An assignment with `protectHighlights` therefore gives its repaint the tone of the original while loading. [RepaintTone](RepaintTone.swift) compares the two averaged over a few texels, ground and paint apart and never across the edge of a cell, and shifts the colors of the repaint by the difference. The fine detail stays that of the repaint. Seams that the disc itself has remain.

## Rendering boundary

[StreetMaterials](StreetMaterials.swift) reads the assignments, and [StreetSurfaces](../../Sources/SH1/SH1Rendering/StreetSurfaces.swift) splits whole triangles by them at load time. [SHRendering](../../Packages/SHEngine/Sources/SHRendering/LayeredMaterial.swift) decodes material data and binds the maps for [LayeredSurface.metal](../../Packages/SHEngine/Sources/SHRendering/Shaders/LayeredSurface.metal). [AsphaltDetail.metal](AsphaltDetail.metal) applies the SH1 masks. The base game calls it from [StreetSurface.metal](../../Sources/SH1/SH1Rendering/Resources/Shaders/StreetSurface.metal), which also holds the fog functions shared by the two lighting paths. Mode changes update a uniform on existing draws. Upscaled borrows the wear texture slot for a repaint and returns it on exit. The detail texture and the optional mod layer stay bound.

## Enhanced lighting

The **Enhanced** lighting selects standard Atomic `TextureMaterial` instances for the street, foliage and actors through `ShaderMaterial.baked`. This replaces the custom fragment for those draws. Atomic handles lights, shadows, normal mapping, triplanar parallax occlusion and distance fog. Foliage keeps its painted lighting. The **Layered** fog adds the existing drifting patches over engine fog. **Off** disables both. Returning to Original or Dynamic restores the PAL ramp and previous material selections.

A surface set to Upscaled or Layered keeps its shader: [LitSurface](../../Sources/SH1/SH1Rendering/LitSurface.swift) gives its color to the engine, which lights it like the texture of the disc. The PBR maps apply when **Asphalt** is set to Physical. Original shows the lit texture of the disc. The switch of the mod and the Enhanced preset choose Upscaled if there is a repaint, and otherwise Layered.

The mod **Overcast Sky** replaces the ambient light with a [sky](../OvercastSky/StreetAtmosphere.swift) that lights every Enhanced material and reflects in it. The materials themselves do not change.

For opaque palettes, a calm copy of the original TIM modulates the color through the secondary UV channel. [StreetTint](StreetTint.swift) makes it in memory when the location loads and the maps are there. It keeps road paint, covers and stains and averages the colored dither, which reads as noise over a detailed material. [StreetPatches](../StreetPatches.swift) adds lighter and darker areas several metres across through the vertex colors, so they never repeat. Only Enhanced reads either. The triplanar maps repeat over the whole palette, including paint and covers. Per-pixel protection masks are specific to the SH1 shaders. Cutout palettes keep their original UVs and alpha. Missing, mismatched or incomplete map sets fall back to a lit TIM.

### Bake local maps

The [offline tool](../../Tools/Materials/BakeSurface.swift) estimates relief and roughness from the two scans. These are artistic estimates. Use the same JSON for the bake and the scene. From the repository root run

```sh
mkdir -p .build
swiftc -O Tools/Materials/BakeSurface.swift -o .build/bake-surface
.build/bake-surface Mods/HDTextures/Materials/Asphalt.json <folder with Asphalt.png>
```

The tool writes four 2048 × 2048 linear PNGs beside the sheet, replacing earlier outputs with those names. Keep the original sheet for the SH1 modes. Reload the location after changing maps.

| Suffix | Stored data |
| --- | --- |
| `-Color.png` | Linear tint multiplier, 0.25 is neutral with the lightmap weight of four |
| `-Normal.png` | Tangent-space normal, positive U and V follow the image axes used by Atomic |
| `-Height.png` | White at the top and black at the deepest point |
| `-ORM.png` | Red for occlusion, green for roughness, blue for metallic (zero) |

The `pbr` block in [Asphalt.json](Materials/Asphalt.json) sets the repeat period in metres, grain and crack depths in millimetres, and dry and wet roughness. `grainContrast` sets how strongly the stones show in the color. `dampShare` is the share of damp ground from 0 to 1 and `dampMeters` the size of its patches. `dampEdge` sets how gradually a patch ends and `dampDarkening` how much darker it is. Keep the edges soft: a clear edge reads as the shadow of a tree. The tool draws the cracks itself, because in the scan they are only a pixel or two wide. They affect only the bake. The bundled values are tuned for the distance of the original game camera. The bake uses a whole number of grain repeats and a patch of the larger wear scan. Use a period no larger than `wear.meters`. Rebuild all four maps after changing the scans or bake settings. Maps baked with another period appear at the wrong scale. The renderer uses the sum of the two depths as the displacement scale. Setting both to zero after baking disables parallax while keeping the normal map.
