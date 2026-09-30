# What has been run, and what has not

## Run, and passing

Everything below was executed on this machine — Godot 4.7.2, Metal, Forward+.

| what | how it was checked |
|---|---|
| the pipeline end to end | `./check.sh rigs` — three rigs, three resolutions, 3/3 pass the look |
| palette conformance | every frame checked with `check_look.py`; no off-palette pixel in any of them |
| outline detection | `./check.sh debug edges` — 720 marked pixels, clean 1px silhouettes |
| outline application | diffed against `--no-outlines`: exactly 720 pixels changed, one per detected edge |
| per-asset outlines | `./check.sh debug mask` — the opted-out backdrop is black, everything else white, and it has no outline in the final frame |
| GLSL vs reference | `./check.sh oracle` — 99.92% of pixels identical (57,555 / 57,600) |
| shading quality | `./check.sh zoom` at 4x: flat bands, 1px rim, no anti-aliasing, no speckle |
| dynamic shadows | visible in the isometric shot, cast by the sphere and torus onto the ground |
| `tools/png.py` | all 84 PNGs in `greenhouse_idle/sprites` decoded; byte-exact write round trip |
| Oklab | sRGB round trip within 1/255 on black, white and three mid tones |
| `tools/palette.py` | 24,611 colours off real art, reduced to a coherent 32-entry palette |
| `tools/selftest.py` | the reference chain alone, no GPU: 19 colours out, all on-palette |

`./check.sh selftest` needs no GPU, no Godot and no network. `./check.sh
oracle` needs Godot and is the one that matters most.

## Not verified

- **Camera snapping in motion.** `pixel_camera.gd` snaps to whole pixels, and
  the arithmetic is right, but every test so far is a still frame. The failure
  it prevents — crawling, shimmering edges — only appears while the camera
  moves, so it has not actually been observed working. Needs a moving-camera
  test, and the comparison to make is `--no-snap` against snapped, in motion.
- **Sub-pixel camera offset.** Snapping fixes shimmer by making the camera move
  in visible steps. The technique that gets smooth motion back — snap the
  camera, pass the remainder to the upscale blit — is not implemented.
- **Performance.** The palette search is a loop over 32 entries per pixel, and
  the mask pass renders the scene a second time. At 320x180 on an M5 neither
  registered, and neither has been measured on anything slower or in a scene
  with real geometry counts.
- **Anything at scale.** The demo is six primitives. No textured models, no
  transparency, no particles, no animated characters.

## Known sharp edges

- **Forward+ only**, and that is not a setting that can be relaxed — see the
  README. It also rules out the web export target Compatibility is usually
  chosen for.
- **The palette is a seed, not a palette.** `greenhouse_32` is median cut over
  the previous game's art. It is coherent and it is not hand-tuned: no
  structured ramps, so a shading band can jump hue between steps. It also
  wastes entries on near-identical darks.
- **`posterize_levels` is global.** One band count for the whole frame; a
  scene mixing a large flat wall with a small detailed prop wants two.
- **`outline.darken_L` is a blunt instrument.** It steps down in Oklab and
  re-snaps, so on already-dark objects the outline lands on the same palette
  entry and disappears. It was raised from 0.18 to 0.34 for exactly this
  reason, which is a workaround for the palette not having ramps.
- **`tools/quantize.py` is slow** — seconds per frame. Deliberate: it is the
  reference implementation, not the runtime.
