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
| performance | `./check.sh bench` — 1.85 ms/frame at 320x180 with everything on, and every configuration within the noise floor of every other: the look, the outline pass and the mask pass are all free at shipping resolution. The cost only clears the floor at `--res 1920x1080`, where the look is 0.69 ms |
| the Oklab precompute | 1080p: the look went 2.37 ms → 0.79 ms, and the oracle still reports 99.92% |
| mask pass scaling | at 320x180, indistinguishable from zero at 0, 200 and 800 extra objects — all six configurations land on the same 1.84 ms floor. Re-measured after the bench was rewritten; the older per-object numbers in this table came out of the mean-of-one-block estimator and are not reliable |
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
| the addon in an empty project | `./check.sh newproject` -- a project built from scratch in /tmp containing three files plus `addons/pixel_forge/`, nothing else copied: 480x270, palette-exact, outlines present, ground correctly opted out |
| the addon did not change the look | oracle 99.66% before the move and 99.66% after; both showcase scenes still pass their own palettes; rigs 3/3 |
| ordered dithering | `dither: bayer4` on BOTH sides: oracle 99.50%. Visibly stipples the transition between two ramp steps rather than banding hard |
| normals rebuilt from depth | `./check.sh normals` -- see the table below, and `docs/web-export.md` |
| the pipeline under Compatibility | it compiles and runs, which it could not before the post shader was split. The frame is wrong; `./check.sh compat` measures how wrong |
| cost after the refactor | 320x180: whole look +0.99 ms, outline pass +0.87 ms, mask viewport +0.82 ms. No regression from sharing the snap between post and water |
| per-material ramp snap | grove: 59% of pixels changed, still 1/1 on the palette. `./check.sh debug ramps` shows the wheat field on ramp 2, trees on 3, trunks on 4, rocks on 6, exactly as the materials name them |
| the roughness channel is free | with `reflected_light_source` DISABLED, the lit frame is byte-identical whether the surface shader writes ROUGHNESS = 1.0 or a ramp id: 57600/57600 pixels. Before disabling it, 31% differed |
| light-aware outlines | grove, 3625 edges found: at skip_contrast 0.40, 3258 drawn and 367 skipped. Lit edges take a rim UP the ramp, shadowed ones a step DOWN; 99.05% of the frame is unchanged because outlines are 1.4% of it |
| cost of both | 320x180, clean reading: whole look +0.74 ms, outline pass +0.37 ms, mask viewport +0.78 ms. The ramp search and the four contrast taps are below the noise |
| the authored-image path | `./check.sh texture` -- a sign sampled from look/textures/sign.png: palette-exact, and switching the texture off changes 219 pixels, so the sampler demonstrably reaches the frame |
| per-material band ranges | the sign's gold arrow survives quantization on its own range where the scene's range clamped it away |
| a level round trip | `./check.sh level` -- grove saved as a .tscn and read back into a fresh run: 230400/230400 pixels identical |
| water within a ramp | grove still 1/1 on its own palette with the water constrained to the water ramp |
| the addon defaults are current | `./check.sh newproject` refuses to run against stale ones |
| one object with several material slots | `./check.sh slots` -- 3 surfaces, 2 by material name, 1 by colour, frame palette-exact |
| the character after all of it | `./check.sh character` still 49 distinct frames with the clock off and 13 at 12fps |

`./check.sh selftest` needs no GPU, no Godot and no network. `./check.sh
oracle` needs Godot and is the one that matters most.

## The web spike, measured

The question was whether the outline pass can get its normals from the depth
buffer, so the pipeline stops being Forward+ only. Full account in
`docs/web-export.md`; reproduce with `./check.sh normals`.

**Three reconstructions, against the normal-roughness buffer:**

| | median angle | 90th pct | 99th pct |
|---|---|---|---|
| nearer neighbour per axis (what ships) | 0.00 deg | 0.78 | 124.95 |
| screen-space derivatives | 0.00 deg | 1.34 | 124.95 |
| plain forward differences | 0.00 deg | 2.04 | 124.95 |

Those numbers are nearly identical and they are *not* the measurement that
matters, which is the point worth keeping. The outline pass is a threshold on
the 1% that disagree, so a frame can be 94% within 5 degrees and still have
every silhouette drawn twice:

| outline pass, side-on demo | kept | invented |
|---|---|---|
| nearer neighbour per axis | 689 / 691 (99.7%) | **0** |
| plain forward differences | 691 / 691 (100%) | **699** |

**And the demo scene was not representative.** It is built from Godot's own
primitives, which are smooth shaded -- the opposite of the premise that the
reconstruction relies on. On the flat-shaded showcase geometry:

| grove, 640x360 | kept | invented |
|---|---|---|
| nearer neighbour per axis | 2635 / 3316 (79.5%) | 307 (9.3%) |
| plain forward differences | 2580 (77.8%) | 2417 (72.9%) |
| silhouettes only (normal test off) | 1172 / 1253 (93.5%) | 17 (1.4%) |

The loss is concentrated entirely in interior creases, and structurally so: a
crease is a normal discontinuity across a surface that is continuous in depth,
so there is no step for a depth-derived normal to see.

**The screen-space-derivative version cannot be used at all**, which no amount
of measuring its angles would have revealed. `dFdx` is a property of the 2x2
fragment quad, not a function of a coordinate, so it can only report the
current fragment's normal -- and the outline test needs the neighbour's.

**Colour space under Compatibility**, sweeping both flags against grove:

| screen linear | albedo linear | off-palette pixels |
|---|---|---|
| no | no | 61,458 |
| no | yes | 228,795 |
| yes | no | 8,114 |
| yes | yes | 228,795 |

Which is why they are two uniforms and not one. But palette conformance turned
out to be the wrong metric: every one of those four is 51/255 or worse in mean
channel difference against the Forward+ *picture*, and the lit frame alone --
`--debug 5`, before any look math -- already differs by 33/255. The remaining
work is lighting parity, not colour conversion.

## The character test

The first asset in the repo with a skeleton, and the two questions the handover
says only a character can answer. `./check.sh character` builds it, measures
it and opens both contact sheets.

| | |
|---|---|
| skeletal animation on the stepped clock | **works.** One second of motion gives 49 distinct frames with the clock off and 13 with it on at 12fps -- the same 13 static geometry gives. Skinning does not keep moving underneath the step |
| the rig survived export | `tools/gltf.py` reports 1 skin, 11 joints, 1 animation, 33 channels, 1.042 s |
| silhouette at the size a game draws one | 53 px tall at scale 1.0 and **27 px at scale 0.5**, both palette-clean, and the walk still reads as a walk at 27 |
| the asset contract held | the glTF carries no materials, only `arm_L__clay` names, exactly like the static scenes |

The character is generated by `blender/character.py` rather than downloaded.
A character pack would be more representative and is the right SECOND test, but
it arrives with UVs, textures and a material setup this pipeline does not use,
and a thing that looks wrong for three reasons at once teaches nothing.

**What the test showed that was not being asked about:** a character needs more
tonal separation than a landscape does. The figure is one flat mass of its
material's colour and the limbs barely separate from the torso -- what actually
does the separating at 27 px is the light rim from the light-aware outline
work, which is doing more here than it does anywhere in either showcase scene.
A character wants either several materials or a ramp with more range in it.
That is art direction and it is not a pipeline problem, but it is the thing to
know before modelling one.

## Materials come off slots now, and node names mean nothing

A model used to need one object per colour, because materials were assigned per
MeshInstance3D from a `thing__material` object name. That was never a property
of the look -- only of how this happened to assign -- and it was the single
most artificial thing the pipeline asked of a modeller.

A surface now resolves two ways: its material's NAME, then the nearest library
material by colour in Oklab. Model a chair as one object with slots called
`wood` and `cloth`, which is what anybody who models reaches for anyway.

| what | how it was checked |
|---|---|
| one object, several colours | `./check.sh slots` -- `blender/make_chair.py` builds ONE object with three slots and the check asserts the counts: 2 resolve by material name, 1 (`some_metal_thing`, a name no library has) by colour |
| the name convention is gone everywhere | grove exports 5 named materials instead of 69 name-mangled nodes, and 0 of its 69 nodes contain `__`. All 69 surfaces resolve by name |
| the showcase still renders identically | grove 1/1 and mare 1/1 on their own palettes after re-export |
| Blender material names survive the round trip | probed directly: a 2-slot cube exports as 2 primitives, and Godot exposes `resource_name` as `wood`/`cloth` plus `albedo_color` for the colour fallback |

**Why the object-name path was removed rather than kept as a fallback.** It
coupled a NODE NAME to rendering -- the first thing somebody renames in an
editor, and something Godot mangles on duplicate; the code already had a hack
stripping `.001` suffixes and that hack was the friction showing. `PixelLevel`
had already argued the same point in the opposite direction, classifying loaded
objects by `scene_file_path` precisely because a renamed node is still the same
model. And keeping it meant this repo's own assets were structurally unlike any
asset a game would bring, so grove and mare exercised a path no downstream
project would ever take.

A surface with no material at all resolves to nothing, keeps what the importer
gave it, renders obviously wrong and warns. Deliberate: a surface quietly
defaulting to `stone` is a mistake nobody finds.

## Four things the look gained, and what each one is measured by

All four move a PALETTE INDEX rather than a colour, which is the same move the
outline already made and is why they compose by addition instead of overwriting
each other. A pixel ends up at its material's ramp entry, minus contact steps,
minus an outline, plus a highlight, plus a lit rim -- clamped to the ramp. Every
one of them is therefore a colour somebody chose, by construction, and
`check_look.py` cannot be made to fail by any combination of them.

| | |
|---|---|
| **a light can change a colour** | A surface snaps within the run of entries its material named, so a warm light could only ever make green grass a BRIGHTER GREEN. Measured with a `#ff9030` point light on the demo: it added 7144 pixels to the foliage ramp and took 183 away from the warm accent ramp. The same light with the ramp rule off reached accent and wood unprompted -- the lit colour was warm enough all along and had nowhere legal to land. A light now names a ramp, and that ramp joins the set the post pass always searches, which is the sky ramp's mechanism one step further out. `./check.sh torch`: the same light at the same place and energy reaches the accent ramp 22 times naming no ramp and 709 times naming it |
| **a surface can light itself** | `emission` is added to the lit colour and the post pass snaps the result like any other pixel, so a lamp lands on the bright end of its own ramp and stays a palette colour. 176 pixels depend on it in the demo and the frame is palette-exact with it on -- counter-tested with `--no-emission`, because a lamp rendering its flat albedo passes the palette check while glowing not at all, which is exactly how the authored-texture path was once found dead. It lights nothing but itself: Godot needs real GI for that and this pipeline has it off. `./check.sh emissive` |
| **a cone as well as a glow** | `PixelSpotLight`, sharing every line of the ramp logic with `PixelLight` through `PixelLightRamp` -- a separate file because GDScript has single inheritance and the two have to extend `OmniLight3D` and `SpotLight3D`. Lands a different shape from the point light on 17,382 pixels of the same scene |
| **contact shading** | A flat-shaded box lit by a directional light has exactly one value per face, so no light can give a torso volume -- a rim light swept from 1.1 to 16.0 energy moved 12 pixels on the walker and then stopped moving any. A pixel artist darkens the neck, the armpit and the gap between the legs instead, which is occlusion and does not care about normals. One or two steps down the material's own ramp. `./check.sh contact` fails if it covers more than 12% of the frame, because a contact is a thin line |
| **palette cycling** | The index a pixel snapped to stays put and the colour AT it rotates within one ramp -- the oldest animation technique there is, and one that only exists in an indexed pipeline. Driven by the stepped clock, so it steps with everything else. 48,427 pixels turn between two steps of a 4fps cycle on `foliage` and every step is palette-exact, because rotating within a ramp can only land on another entry of that ramp. `./check.sh cycle` |
| **discrete highlights** | Everything here is `specular_disabled`, because the roughness channel carries the ramp id -- so every surface was perfectly matte and wet stone, polished metal and an eye all read the same. A highlight is a step UP the material's own ramp: a hard shape in a palette colour rather than a gloss. It rides a SECOND ROW of the profile texture, since row 0 had no channel left. Computed in the post pass, where the normal and the key light already are, and the half-vector is one uniform for the whole frame because the camera is orthographic. `./check.sh highlight` fails above 5% of the frame |

### Two failures worth keeping, both caught by looking rather than counting

**Contact shading fired on 32% of the frame**, and the first version's own comment
claimed the thing it was failing at. It compared raw depths with a bias scaled
by how square-on the surface faced the camera -- the correction `is_edge` uses --
and reported the entire ground plane, the roof and every step of the demo scene
as a crevice. No bias could have fixed it: on a plane tilted away from the
camera the down-screen half of any sample ring is genuinely nearer, always, so
roughly half the ring passes however it is tuned. Measuring against the pixel's
own TANGENT PLANE has no such failure mode and needs no correction, because a
sample on the same flat surface sits on the plane whatever its angle. 32% to
1.04%. `./check.sh debug contact` showed it as solid grey slabs in one look,
and the pixel counts alone had looked merely large.

**And then on 98.6% of a frame of the walker**, because the background has no
geometry: the normal buffer reads zero there, which decodes to a normal pointing
(-1,-1,-1), and every neighbour in the ring looks like an occluder against it.
Contact shading is skipped at the far plane now.

## A real asset pack, which is the test the handover had been asking for

The handover listed this as the second character test and predicted its
outcome: "a real character pack -- and the thing to watch there is that such a
pack arrives with UVs and textures this pipeline ignores by design". It does,
and the gap between ignoring them and not is larger than expected.

KayKit Adventurers `Knight.glb`: 33 nodes, 9 meshes, one skin of 23 joints, 0
animations (they ship in a separate `Rig_Medium` file), one material named
`knight`.

| | |
|---|---|
| straight in | 9 surfaces, **0 by material name, 9 by colour**. A two-colour blob: helmet and tunic land on the same library entry, because nearest-colour is matching against a flat base albedo that sits under the texture. Palette-exact and unusable |
| one material entry naming the pack's own atlas | 9 surfaces, **9 by material name, 0 by colour**. Helmet, visor, face, armour, belt, gauntlets and sword grip all read, inside the 32-colour palette, at 90 pixels tall |

The recipe is four lines of JSON and is written up in `docs/modelling.md`. Two
of its three rules cost a render each to find: the key must match the material
name INSIDE the glTF (`tools/gltf.py` prints them), and the texture path must
be repo-relative rather than `res://` — `sync_look.py` skips copying anything
already prefixed, and the material then falls back to its flat albedo without
saying so.

Not committed. The pack lives in `~/Downloads`; vendoring a third-party pack is
a licensing decision nobody has made, so the finding is recorded and the files
are not.

## The sweep, and what measuring the measurer found

The handover's next job was a sweep: *is this here because a game needs it, or
because a demo was built on it?* Four of the findings were not about features
at all.

| | |
|---|---|
| **the bench was measuring the machine** | Each configuration was timed once, as one contiguous block, and the block's MEAN was reported. Any interference during a block lands entirely on whichever configuration was running, and nothing in the output says so. At 1920x1080 it reported "no outline pass" at 7.41 ms against 4.49 ms for everything on — switching work OFF measured 65% SLOWER — and the same command minutes later put the outline pass at +1.84 ms where the first run said **-2.93 ms**. Every performance number this repo had ever quoted came out of that estimator. Rewritten: configurations INTERLEAVED across five rounds, the MINIMUM reported rather than the mean (interference is strictly additive, so the fastest round observed is the only estimator one bad round cannot move), and the round-to-round agreement printed beside each reading. Three consecutive runs now put the outline pass at +0.5637, +0.5819 and +0.5823 ms, against a 4.8 ms swing and a sign flip before |
| **a measured answer was never wired up** | `screen_is_linear` and `albedo_is_linear` were both set from `PixelPost.screen_is_linear()`, in two places. The four-way sweep in `docs/web-export.md` had already identified (yes, no) as the right row; the code was running (no, no). Under Compatibility that is 60,234 off-palette pixels against 6,663 — and under Forward+ both answers are true, so no desktop frame and no check in this repo could see it. See `docs/web-export.md` |
| **`assert()` was doing data validation** | Four of them in the addon, guarding a missing look, material library or camera rig. Godot STRIPS `assert()` from a release export, so all four held in the editor and in every check here — all debug builds — and vanished in the only build a player runs. A missing look then returned null from `JSON.parse_string` and the next `data["quantize"]` crashed on a null index, inside the engine, naming nothing. An addon's data files are precisely what goes missing when somebody installs it. `Look.read_json` now reports the path and the fix through `push_error`, which survives the export |
| **a dead branch defended by a wrong comment** | `plugin.gd` skipped any setting whose `get_setting(name, null)` came back null, explaining that an absent setting reads back that way and its default already matches. Probed on 4.7.2 in a project with no `[rendering]` block: all seven return real values, never null. So the branch could not fire — and had it fired it would have hidden the one setting on the list whose engine default is wrong, `default_texture_filter`, which ships as 1 (linear) and wants 0. The check was right by accident, resting on a comment inviting somebody to make it wrong on purpose. Verified after: in the deliberately-empty acceptance project it reports exactly that one setting |

## What the shader was paying for twice

Found by reading the post pass as a hot loop rather than as a description of
the look. All four are exact — `./check.sh shot` on the demo, grove and mare
came back **byte-identical** before and after, and `./check.sh level` still
round-trips 230400/230400.

| | |
|---|---|
| the whole-palette search ran on every ramped pixel | The ramp escape hatch asks "is every ramp in the running markedly worse than the palette at large", which needs a search of all 32 entries. It ran unconditionally and then threw the answer away on the ~99% of pixels that stayed on their ramp — so the feature whose entire purpose is to avoid searching the palette was doing that search anyway. A ramp is a SUBSET of the palette, so `d_all <= d_ramp` always; if `d_ramp` is already within `ramp_tolerance` of zero then `d_ramp - d_all <= d_ramp <= tolerance` whatever `d_all` is, and the surface provably stays on its ramp. Skipped outright on those pixels |
| the centre pixel was read three times | `view_depth(SCREEN_UV)` was computed by `is_edge`, by the atmosphere and by the background test; `view_normal(SCREEN_UV)` by `is_edge` and again by the lit rim; `read_profile(SCREEN_UV)` once for the band range and once for the ramp span. Under `normals_source 1` a single normal is five depth taps and five inverse-projection multiplies, so the most expensive arithmetic in the shader was the part being repeated. Hoisted to one read each |
| the off-ramp path searched the palette twice | `nearest_in_span(lab, 0, palette_size)` found the index, then `pf_snap_to_palette` searched the same range again for the same `lab`. Only an outline moves the lightness in between and so needs the second search; without one the answer was already in hand |
| a divide inside the neighbour loop | `depth_threshold / slope` recomputed per neighbour from values that do not change across the loop |

Measured on the rewritten bench, at `--res 1920x1080` where per-pixel cost
clears the noise floor: the look went **0.945 ms → 0.689 ms, 27% cheaper**, and
the whole frame 2.79 → 2.55 ms. At 320x180 it was free before and is still
free; this is headroom for a bigger frame or a busier scene, not a fix for
anything that was slow.

## Three things a thrown-away demo found

Building an isometric demo on free asset packs was meant to answer what the
pipeline does with art it did not author. It answered that, and turned up three
bugs in the pipeline itself that nothing here was positioned to see.

| | |
|---|---|
| the addon shipped a STALE look | `defaults/` is generated and had not been regenerated since the day it was written, so ramps, the sky ramp, the ramp tolerance and light-aware outlines were all absent from any project installing the addon. Nine of ten materials had no ramp. `./check.sh newproject` passed throughout, because a frame rendered with half the look switched off is still palette-exact -- the test was asking a question the bug could answer correctly. `tools/sync_defaults.py --check` now refuses to let it rot |
| the blit kept the size it was born with | `PixelStage` worked out its zoom once, in `build()`. Going fullscreen left the picture the size it had been in a 1280x720 window, marooned mid-screen. Recomputed every frame now |
| profile ids were positional | allocated in the order materials were first requested, so a level saved as a `.tscn` baked in ids that addressed different profiles the next run and came back with the wrong ramps and band ranges. `./check.sh level` caught it: 92.2% identical. Ids are derived from the material NAME now and the round trip is byte-exact |

## Per-material band ranges, and the sign that needed one

`posterize_levels` and `posterize_range` were global -- listed here as a sharp
edge, "one band count for the whole frame; a scene mixing a large flat wall
with a small detailed prop wants two". The sign made it concrete rather than
theoretical.

The demo scene spends its bands across L 0.10..0.60, which is measured and
right for its geometry. An authored motif does not live there: the sign's gold
arrow sits at L 0.76, was clamped into the top band, and snapped back onto the
board it was drawn on. The sign rendered as a blank plank and passed the
palette check while doing it.

The ramp lookup texture grew into a per-MATERIAL profile table -- ramp span in
r and g, band range in b and a -- addressed by the same id that already
travelled through the roughness channel. A material can now say where its own
bands are spent. `./check.sh texture` is the counter-test: it renders the
frame with the image path on and off and fails if switching it off changes
nothing, because a material falling back to its flat albedo still passes every
other check.

Two rules fell out, both learned by looking rather than reasoning:

- **A textured motif must NOT name a ramp.** The sign was first given `wood`,
  because its plate is wooden, and the gold arrow snapped into the wood run
  and vanished. A ramp is right for a material that IS one colour and exactly
  wrong for a texture whose job is to carry several.
- **Ground is the opposite case.** It maps to a single flat region of an
  atlas, so it has no per-face colour to protect and wants both a ramp and a
  procedural surface pattern.

## The sky was rendering in lake and rock colours

Found by the owner panning the camera up and noticing there was nothing above
the horizon worth looking at, and separately that distance was not reading as
distance.

**The background carries no ramp id, because it is not geometry.** It fell
through to a search of the whole palette and landed on whatever was nearest in
Oklab. On grove that was 22,506 pixels of the WATER ramp and 21,799 of the
STONE ramp, while the palette's own four-entry sky ramp went entirely unused.

**And the haze was aimed at a colour the palette does not contain.** grove's
sky ramp is warm -- `#655065 #b27072 #e2a686 #fee2cc`, a golden-hour sky --
while `atmosphere.color` was a cool blue `#8aa6c8` and the sky gradient's
zenith was `#4a6085`. Distant surfaces therefore faded toward a blue that
exists nowhere in the palette and snapped to the nearest thing that does: the
stone ramp. Distance read as grey patches rather than as air.

Every frame passed the palette check throughout, because landing on the WRONG
palette entry is still landing on a palette entry. The look file had stated the
rule for weeks, in `stylize._pairing`, as a note nobody could execute.

Fixed three ways:

| | |
|---|---|
| the background snaps within the sky ramp | detected from the depth buffer, since nothing else knows a pixel is sky |
| the sky ramp joins the search for every ramped surface | so haze has somewhere legal to land, with no threshold and no contour -- as a pixel fades, the sky entries simply start winning the same nearest-in-Oklab contest everything else is decided by |
| `./check.sh pairing` | judges a look against itself: `atmosphere.color` and `light.sky_gradient` must be entries of the ramp `quantize.sky_ramp` names, and every surface material must name a ramp the palette has |

The check was counter-tested by putting the old `#8aa6c8` back, and it fails
with the reason.

The fade was also simply detuned. Swept on grove against the no-atmosphere
frame: `0.34/0.34/0.86` changes 10% of pixels and reads as no depth cue at all,
`0.5/0.18/0.75` changes 44% and reads as distance, `0.8/0.10/0.70` changes 78%
and the far half is haze, `1.0/0.05/0.60` changes 89% and the scene is gone.
grove now uses the default look's own numbers. **mare was left alone** -- its
atmosphere note says there is no air on a moon and distance should not fade,
which is an art decision with a reason attached.

## Two things the ramp work turned up

**Environment reflections were on, and nobody had asked for them.** Smuggling a
ramp id through the roughness channel moved the lit frame on 31% of pixels by up
to 11/255 -- invisible to look at, and enough to flip band decisions and show up
as oracle drift from 99.59% to 99.09%. The cause is reflection blur, which is
driven by roughness. Disabling `reflected_light_source` makes the channel
genuinely free, makes two materials with the same albedo shade identically
whichever ramps they name, and takes the oracle to 99.66% -- better than before
the ramps went in, because the reflections were themselves a term the python
reference never modelled.

**The atmosphere stopped working the moment the ramp constraint went in, and
said nothing.** Haze pulls a distant surface toward the sky colour; a wheat ramp
contains no sky colours; so the constrained search dragged every hazed pixel
back onto gold and the distance fade simply vanished. The fix is a comparison
rather than a depth threshold: if the best entry inside the ramp is markedly
worse than the best entry anywhere, the pixel has stopped being the colour of
its material and the ramp is let go. Swept on grove:

| ramp_tolerance | result |
|---|---|
| 0.02 | everything stays on-ramp, haze gone entirely |
| 0.005 | ramps clean, horizon hazy -- what ships |
| 0.002 | so much is let go the wheat is muddy again |

## A pre-existing break, found by running the thing

`./check.sh selftest` had been failing with `KeyError: 'depth_near'`. No rig
file carries that key and none should -- the near plane is a property of the
camera, not of the shot -- so it broke silently whenever the rigs stopped
listing it, and the failure read as a missing rig rather than as a stale
reference. Fixed to `rig.get("depth_near", 0.05)`, which is PixelCamera's own
near plane. It now reports 18 colours, all on-palette.

Worth recording because `VERIFY.md` claimed it passed. A check nobody runs is
indistinguishable from a check that does not exist.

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

- **Whether skip_contrast 0.40 and ramp_tolerance 0.005 are the right
  numbers.** Both were swept and both were chosen by eye on one scene, in a
  still. They are defensible defaults and they are art decisions sitting in the
  look file for exactly that reason.
- **Whether water on a ramp is right in motion.** Water now snaps within a
  ramp it names -- its span is handed over directly, since a transparent
  surface writes no roughness channel to carry a profile id. It keeps a pond
  reading as one material however much the bank behind it varies, and it has
  not been judged with the view through the water changing at speed.
- **The light rim in motion.** A rim that depends on the dot product of a
  normal and the key light will pop as an object turns. It has not been looked
  at with anything rotating.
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
- **Whether the reconstruction is right in MOTION.** Every normals number
  above is from single frames. Whether the reconstructed outlines are stable
  frame to frame, or crawl, has not been looked at.
- **Which of the three outline options is the right one for a web build.**
  Silhouette-only, full reconstruction, or desktop-only fidelity -- the numbers
  are in, the art decision is not made.
- **Anything under Compatibility beyond "it compiles and runs".** The frame is
  measurably wrong and the cause is upstream of the post pass.
- **Anything but an M5.** All numbers are from one machine with a very fast
  GPU. The palette loop is the part that would hurt first on weaker hardware.
- **Non-integer window sizes.** `zoom` floors to a whole number, so a window
  smaller than the frame or an awkward aspect will letterbox rather than
  scale. Not exercised.

## Known sharp edges

- **Forward+ for the desktop build.** The Compatibility variant exists, runs,
  and does not yet produce the same picture -- see `docs/web-export.md`.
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
