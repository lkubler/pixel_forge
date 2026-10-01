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
| sub-pixel offset | `./check.sh motion` — 2 of 8 quarter-pixel steps change the view with it off, 8 of 8 with it on |
| performance | `./check.sh bench` — 2.54 ms/frame at 320x180 with everything on; the look itself below the noise floor |
| the Oklab precompute | 1080p: the look went 2.37 ms → 0.79 ms, and the oracle still reports 99.92% |
| mask pass scaling | +0.70 ms at 6 objects, +0.66 ms at 300, +1.51 ms at 1200 |
| ramp generator | 8 ramps, 32 colours, hue rotating toward the sky in shadow and the sun in light |
| hue shift in both implementations | oracle still agrees at 99.75% with the shift live on both sides |
| posterize_range | `tools/levels.py` measured the demo at L 0.42–0.53 for 80% of pixels — 8 bands across 0..1 put 7 of them where there was no image |
| stepped animation clock | `./check.sh anim` — one second of motion gives 60 distinct frames with the clock off, 13 with it on at 12fps |
| the whole asset path | Blender 5.2 builds both showcase scenes, exports glTF, Godot loads them and materialises 69 and 50 meshes by name |
| both showcase looks | grove passes its own 32-colour palette, mare passes its own 28-colour one, from the same code |
| water | renders on both rigs -- top face under a tilted camera, vertical cross-section side-on, one material; 3/3 rigs pass the look with it in the scene |
| refraction | the view through the water bends by the ripples, in whole texels, with a depth guard so geometry in FRONT of the water is never smeared into it |
| water cost | 3.45 ms/frame with it, 2.89 ms without -- about 0.56 ms, at 320x180 |
| resolution scale | the same scene at 0.5x, 1x and 2x: 240x135, 480x270, 960x540, identical framing |
| texel-locked triplanar | 4x zoom on the brick/grass boundary: one-pixel mortar lines, no anti-aliasing, hard triplanar transitions, all on-palette |
| textured scene, whole look | 2.86 ms/frame (350 fps) at 320x180; the look itself 0.72 ms; oracle holds at 99.65% |
| cost of the stylize stages | 320x180 with everything on: 3.61 ms/frame (277 fps), a whole look of 1.19 ms |

`./check.sh selftest` needs no GPU, no Godot and no network. `./check.sh
oracle` needs Godot and is the one that matters most.

## Transparency, and what it cost to find out

Adding water surfaced a constraint in the post-process design that nothing
before it had touched, and it took six isolation runs to pin down because
every failure was silent.

**Godot copies the screen once, after the opaque pass and before the
transparent one.** The post quad therefore can never see a transparent
surface -- and sorted last, it covers the screen with a copy taken before that
surface existed, so every transparent object in the scene disappears. Not
drawn over: gone, no error, no warning.

The fix is to sort the quad FIRST among transparents, which is the opposite of
the obvious choice. It finishes the opaque frame and gets out of the way;
transparent surfaces then draw on top and carry the palette themselves.

Two more silent failures on the way, both worth knowing:

- **A `hint_depth_texture` sampler in an OPAQUE material makes the object
  vanish.** No error. Water has to be transparent for its depth read to work
  at all, which is not a stylistic choice.
- **Alpha blending breaks the palette guarantee.** The average of two palette
  entries is not a palette entry, so hardware-blended water put 137
  off-palette colours into the frame and took the look check from 3/3 to 0/3
  with nothing visibly wrong. The water now samples what is behind it, mixes
  in the shader, and snaps the result, with ALPHA pinned at 1.
- **And it must be `unshaded`.** It computes and snaps its own colour; letting
  the lighting multiply that afterwards lands every entry a hair off-palette.

## Two measurements that were wrong before they were right

Worth recording, because both produced confident, plausible, meaningless
numbers.

**Wall clock on a busy machine.** The bench measures wall clock, so it
measures the machine too. One reading came back at 9.97ms against 3.45ms
moments later -- a 3x "regression" that was entirely another Godot instance
still shutting down. Distrust any single reading that disagrees with the one
before it.

**Wall clock with vsync on.** Every configuration came back at 16.670 ms and
the tool reported that the entire look costs 0.002 ms. That is not a
measurement of the look, it is a measurement of 60Hz.

**`viewport_get_measured_render_time_gpu`.** Returns a flat 0.0000 on this
Metal backend. The API exists, compiles, runs, and is not implemented — so
the second version of the bench reported zeros for everything with no error
anywhere.

The number that finally meant something was wall clock with vsync explicitly
disabled, `Engine.max_fps = 0`, a 30-frame warm-up to get shader variant
compilation out of the timed window, and a `--res` override so the per-pixel
cost could be amplified above the noise floor.

## A result worth not overselling

The animation test separates stepped time from snapped positions, and they do
very different amounts of work:

| stepped time | snapped positions | distinct frames per second |
|---|---|---|
| off | off | 60 |
| off | on | 50 |
| 12 fps | off | 13 |
| 12 fps | on | 13 |

Snapping positions alone removes a sixth of the frames, because sub-pixel
moves stop producing new pictures. But **once the clock is on it adds nothing
measurable** — between steps nothing moves at all, so there is no sub-pixel
drift left for the grid to absorb. It is kept because it costs nothing and
makes a *static* object's silhouette land predictably, but the honest reading
is that the clock is doing essentially all of the work here.

## Four scene bugs worth remembering

All four cost a render each and none of them was in the shader.

- **A square lake over a round basin floods the field.** Its corners sat above
  the surrounding ground, so water covered the wheat halfway to the horizon.
- **Atmosphere start/end are fractions of the rig's depth_far, not world
  units.** Tuned for a 15-unit room they put the far field 62% of the way to
  the haze colour at 30 units out, and gold wheat turned teal — which read as
  a lake in the wrong place rather than as haze.
- **A terrain grid has no underside.** Any ray starting below it sees straight
  through to the background, which drew a band of raw sky along the bottom of
  the frame.
- **And the slab that fixes that must sit below the DEEPEST point**, not below
  the average one. Stopped at -0.6 it filled a lake bed at -3.7, and the water
  rendered as solid rock with nothing wrong with the water at all.

With an orthographic camera the frame is a parallel slab, so a shallow angle
slides the bottom edge under the terrain. Lowering the angle for more sky
means raising the target to compensate — the angle that fills a frame with
ground is geometry, not taste.

## Not verified

- **Whether 12fps is the right number.** It is a defensible default and it has
  not been judged against 8, 10 or 15 by eye, in motion, by somebody with an
  opinion. The measurement proves the mechanism works, not that the value is
  right — that is an art decision and it is in the look file for a reason.
- **Interaction between stepped motion and smooth camera.** Stepped objects
  against a smoothly scrolling background is the intent, and it has never been
  looked at with both happening at once at speed.
- **Perceived smoothness.** `./check.sh motion` proves the displayed image
  changes on every quarter-pixel step, which is the mechanism. Whether it
  *looks* smooth to a person at speed is not something a pixel diff can answer
  and has not been judged by eye at play speed.
- **Whether these are good.** They are a first art pass that reads clearly and
  proves the pipeline; they are not finished wallpapers. The wheat still reads
  as texture rather than as a crop, the rocket's fins are flat cards, neither
  scene has sky above its horizon, and nothing has been composed by somebody
  with an eye. That work is art direction and belongs to the person whose
  brand it is.
- **Anything at scale.** The demo is six primitives plus a synthetic load of
  identical boxes. No textured models, no transparency, no particles, no
  animated characters, no real level.
- **Any renderer but Forward+.** `hint_depth_texture` is implemented in
  Compatibility and `hint_normal_roughness_texture` is not, so a
  normals-from-depth path is plausible and entirely untested. See
  `HANDOVER.md`.
- **Anything but an M5.** All numbers are from one machine with a very fast
  GPU. The palette loop is the part that would hurt first on weaker hardware.
- **Non-integer window sizes.** `zoom` floors to a whole number, so a window
  smaller than the frame or an awkward aspect will letterbox rather than
  scale. Not exercised.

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
