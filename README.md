# pixel_forge

A Godot 4 addon that renders a 3D scene as pixel art in real time. You build with real geometry, lights, shadows and collision; pixel_forge renders it at low resolution and quantizes it to a fixed palette, with outlines, on the way to the screen.

![grove and mare showcase scenes](renders/showcase.png)

```
3D scene ──► rendered at 320x180 ──► pixel_post.gdshader ──► screen
Forward+     ortho, pixel-snapped     outline   (depth + normals)
             MSAA/TAA/AA off          posterize (Oklab bands)
                                      palette   (nearest in Oklab)
                                          ▲
                                   look/default.json
```

## Why

Hand-drawn sprites drift apart over time. The 84 hand-drawn sprites of an earlier game of mine contained 24,611 distinct colours, with 48% of pixels outside the top 16. With pixel_forge, one file defines the palette, the light rig and the render rules, and everything on screen goes through it. Lights and shadows are correct by default, and changing the camera or the art direction no longer means redrawing anything.

## Features

**Image**
- Palette quantization in Oklab, with each material shading only along its own colour ramp
- Outlines from depth and normals, darker on the shadow side, a lit rim on the light side, skipped where surfaces already contrast
- Coloured lights (`PixelLight`, `PixelSpotLight`) that shift colours within the palette instead of just brightening them
- Emissive materials, contact shading, hard-edged highlights and palette cycling
- Per-object outline control at runtime: `PixelPost.set_outlined(node, false)`

**Surfaces**
- Procedural world-space surface patterns (grass, brick, planks, plates, thatch) at one texel per screen pixel, no UVs needed
- Water with depth-based colour and shoreline foam, ripples and refraction in whole texels (≈0.56 ms)
- Optional authored textures for things that have to be drawn, such as signs or faces

**Motion and camera**
- Pixel-snapped camera with sub-pixel offset on the final blit, so panning stays smooth
- `PixelClock`: animation in 12 visible steps per second instead of 60, so motion reads as drawn
- Swappable camera rigs (side-on, isometric, ...) as JSON
- One `authoring.scale` setting for how pixelated the game is

**Workflow**
- Levels are ordinary Godot scenes; materials are re-applied from the look on load
- The look lives in `look/default.json`, so two games can share a style without sharing assets

## Install

1. Copy `godot/addons/pixel_forge/` into your project.
2. Enable it under **Project Settings → Plugins**.
3. Add a `PixelStage` node and put your 3D scene under it.

The addon ships with a default look, palette, material library and camera rigs, so it produces a correct frame in an otherwise empty project. `./check.sh newproject` tests exactly that.

See [`godot/addons/pixel_forge/README.md`](godot/addons/pixel_forge/README.md) for the setup details that fail silently if you get them wrong.

## Requirements and limitations

- **Godot 4 with the Forward+ renderer.** A Compatibility variant exists and runs, but it loses interior outlines and the image differs noticeably from Forward+, so web builds don't match desktop yet. Details in [`docs/web-export.md`](docs/web-export.md).
- **The post-process must be a spatial shader on a full-screen quad**, not a `canvas_item` shader, because depth and normals only exist in the 3D pass.
- **Transparent surfaces quantize themselves**, since the post pass can't see them. See [`docs/transparency.md`](docs/transparency.md).

## Performance

Measured on an Apple M5 (Metal, Forward+) with `./check.sh bench`:

| | 320x180 | 1920x1080 |
|---|---|---|
| whole frame, everything on | 2.54 ms (394 fps) | 2.65 ms (378 fps) |
| the look (quantize + outline + mask) | below noise | 0.79 ms |
| mask viewport, 6 objects | +0.70 ms | |
| mask viewport, 1200 objects | +1.51 ms | |

At the target resolution, the look itself doesn't show up against frame-to-frame noise. The palette search scales with palette size × pixels, and the mask viewport scales with scene geometry.

## Showcase scenes

```sh
./check.sh view grove     # golden hour on a lake
./check.sh view mare      # a cold planet under a cold star
./check.sh showcase       # rebuild both and write renders/
```

Both scenes use the same code and shaders. The only difference is the look file, colour ramps and material library. The geometry is generated in Blender (`blender/scenes.py`) and exported as glTF with nothing but material names.

## Development

`./check.sh` runs the demo and every check:

```sh
./check.sh run          # play the demo (1-7 debug views, R rig, O outlines, Esc quit)
./check.sh shot a.png   # screenshot, checked against the look
./check.sh bench        # cost per pass
./check.sh debug edges  # what the outline pass finds
./check.sh oracle       # does the shader still match the Python reference
./check.sh selftest     # reference chain only, no GPU needed
```

Run `./check.sh` without arguments for the full list.

The quantization is implemented twice on purpose: in Python (`tools/quantize.py`, slow and testable) and in GLSL (`pixel_post_core.gdshaderinc`, fast). `./check.sh oracle` renders a frame, runs it through both and compares them; currently 99.59% of pixels are identical, the rest is rounding at band boundaries. Without this check, the two would drift apart unnoticed, since both would still produce plausible pixel art.

The tools in `tools/` use only the Python standard library.

## Layout

| Path | Contents |
|---|---|
| `godot/addons/pixel_forge/` | the addon, the part a game installs |
| `godot/src/demo.gd` | measurement harness, not part of the addon |
| `look/` | look, camera rigs, palettes, ramps and material library |
| `blender/` | scene generation for the showcase |
| `docs/` | modelling guide, transparency rules, web export notes |
| `tools/` | Python reference implementation and checkers |

## License

MIT, see [LICENSE](LICENSE).
