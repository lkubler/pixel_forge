# pixel_forge

A pixel art pipeline that starts in 3D. Model rough shapes in Blender,
photograph them through a fixed look, get sprites that are on-palette,
outlined, lit and consistent — across scenes, across perspectives, and across
games.

Built after `greenhouse_idle`, where the art was the bottleneck.

```
    .blend ──► bake.py ──► diffuse / normal / depth ──► quantize.py ──► sprite
   geometry     camera          raw passes              palette snap    on-palette
   materials    lights          supersampled            outline         binary alpha
                               (Blender)                (stdlib python)

                            look/default.json
                    read by both ends, and by the checker
```

## The thing that is actually being bought

Not "3D means I don't have to be good at art." A bad blockout renders to bad
pixel art, and the model still has to be built. What a pipeline buys is four
things a sprite folder cannot:

- **Coherence by construction.** One palette, one light rig, one set of render
  rules, in one file, applied to everything. `greenhouse_idle`'s 84 hand-drawn
  sprites contain **24,611 distinct colours**, with 48% of pixels outside the
  top 16 — measured with `./check.sh palette`. That is not a criticism of the
  drawings; it is what happens to any hand-drawn set without a palette to
  answer to.
- **Lighting that is free and correct.** Depth and normals come out of the
  render for nothing. A sprite that ships its own normal map takes a dynamic
  light in Godot and shades correctly, from any angle, without anyone drawing
  a second frame.
- **Perspective as a parameter.** The same scene renders side-on, isometric or
  three-quarter by naming a different rig. The cost of changing your mind
  about the camera stops being "redraw everything".
- **A look that outlives the game.** The look file is not a project asset. Two
  games sharing `look/default.json` look related even with no asset in common.

## The two architectures, and which one this is

There are two ways to do 3D-derived pixel art, and they are not variations —
they are different games.

**Real time.** Build the game in 3D, render into a small buffer, quantize the
composited frame every frame. This is what the Red Giraffe videos do, in
Unity. Full camera freedom, real shadows, no bake step. It also means your
game is a 3D game — physics, collision and tooling all move into 3D, which for
a Noita-style side view is a large bet to place before the game exists.

**Baked.** Render sprites offline, ship 2D. Godot stays 2D, the simulation
stays 2D, load is zero at runtime, and the output is inspectable files you can
touch up in Aseprite. The cost is that the camera is chosen at bake time.

**This repo bakes** — and then claws back most of what baking usually loses, by
shipping the normal and depth passes alongside the sprite. Lighting stays
dynamic at runtime because the sprite knows which way its surfaces face. Only
the *camera* is baked, and re-baking is a command, not a week.

## Using it

```sh
./check.sh selftest                          # prove the chain, no Blender needed
./check.sh palette ../greenhouse_idle/sprites    # what is this art made of
./check.sh reduce 32 ../greenhouse_idle/sprites  # ...turn it into a palette
./check.sh bake scene.blend side_on shed     # Blender: render the passes
./check.sh quantize out/raw/shed             # ...and turn them into a sprite
./check.sh normals  out/raw/shed side_on     # ...and a Godot-ready normal map
./check.sh look out/shed.png                 # does it obey the look
```

`./check.sh look` is the one to wire into a build. It is the `art_check` of
this repo: it takes any PNG, from any source, and says whether it belongs in
the game — off-palette colours with their nearest legal neighbour, soft alpha,
and the 2x-export trap where a file is secretly a blow-up of a smaller drawing.

## Layout

| path | what |
|---|---|
| `look/default.json` | the look. Resolution, palette, render rules, light rig |
| `look/rigs/*.json` | camera rigs. `side_on` is the Noita view |
| `look/palettes/*` | palettes, as JSON, a strip to look at, and a LUT for shaders |
| `blender/bake.py` | runs inside Blender, writes the three passes |
| `tools/*.py` | everything after the render. Stdlib only, no pip |
| `godot/*.gdshader` | runtime half: normal-mapped lighting, palette post-process |
| `VERIFY.md` | what has actually been run, and what has not |

Nothing in `tools/` imports anything that is not in the standard library. That
is deliberate: the same files have to run inside Blender's bundled Python,
which has numpy and no Pillow, and a pipeline that needs a working `pip`
before it can check a PNG is a pipeline nobody runs on a Sunday.
