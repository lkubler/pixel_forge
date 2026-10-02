#!/usr/bin/env bash
# The way into this repo.
#
#   ./check.sh sync                  # push look/ into the Godot project
#   ./check.sh run                   # play the demo, and LOOK at it. The window
#                                    #   stays open: 1-7 debug views, R rig,
#                                    #   O outlines, Q quantize, S snap,
#                                    #   P sub-pixel, T steps, [ ] elevation,
#                                    #   - = camera target, arrows pan, Esc quit
#   ./check.sh shot /tmp/a.png       # ...and a picture of it
#   ./check.sh shot /tmp/a.png --rig isometric      # the same scene, turned
#   ./check.sh debug edges           # what the outline pass is finding
#   ./check.sh debug mask            # ...and which objects are allowed one
#   ./check.sh rigs                  # every rig, ONE window, one contact sheet
#   ./check.sh bench                 # what the look costs, pass by pass
#   ./check.sh bench --res 1920x1080 # ...where the per-pixel cost is visible
#   ./check.sh motion                # does sub-pixel offset actually do anything
#   ./check.sh anim                  # does the stepped clock actually step
#   ./check.sh oracle                # does the GLSL agree with the python
#   ./check.sh normals               # can normals come from depth instead of
#                                    #   the buffer web exports do not have
#   ./check.sh compat                # how far the Compatibility renderer (what
#                                    #   a web export uses) is from Forward+
#   ./check.sh newproject            # the addon, installed into an EMPTY
#                                    #   project, with nothing else copied in
#   ./check.sh horizon grove         # how much sky each camera angle gets, as
#                                    #   one contact sheet, opened to look at.
#                                    #   `./check.sh view grove` then dials it
#                                    #   in live with [ ] and - =
#   ./check.sh look /tmp/a.png       # does a frame obey the look
#   ./check.sh pairing               # does every look aim at colours its own
#                                    #   palette actually contains
#   ./check.sh defaults              # regenerate the addon's shipped look
#   ./check.sh texture               # does the authored-image path actually
#                                    #   reach the frame, and stay on-palette
#   ./check.sh level                 # a level survives being written out as a
#                                    #   .tscn and read back
#   ./check.sh slots                 # one object, several material slots:
#                                    #   does a chair come out the right colours
#   ./check.sh torch                 # a coloured light that can actually CHANGE
#                                    #   a colour, not just brighten it
#   ./check.sh emissive              # a surface that lights itself, and the
#                                    #   cone light
#   ./check.sh contact               # darkening where forms meet -- and that it
#                                    #   stays a thin line, not a shading pass
#   ./check.sh cycle                 # palette cycling: the colours turn, the
#                                    #   frame stays on-palette
#   ./check.sh highlight             # discrete speculars, as a hard shape
#   ./check.sh selftest              # the reference chain, no GPU needed
#   ./check.sh bands                 # where the frame lives in lightness, which
#                                    #   is how posterize_range gets chosen
#   ./check.sh palette ../greenhouse_idle/sprites    # what colours is art made of
#   ./check.sh reduce 32 <paths>     # ...cut them down to a palette
#   ./check.sh zoom /tmp/a.png 160 60 100 70         # look at a detail
#   ./check.sh scales                # the same scene at three pixel densities
#   ./check.sh view grove            # OPEN a showcase scene in a window that
#   ./check.sh view mare             #   stays open, under its own look
#   ./check.sh character             # the one asset with a skeleton: does
#                                    #   skinning survive the stepped clock,
#                                    #   and does it read at 26 pixels tall
#   ./check.sh showcase              # build both Blender scenes, render to
#                                    #   renders/, and check each against its look
#
# BLENDER=/path/to/blender if it is not in /Applications. LOOK=look/grove.json
# picks a different look for any of the other commands.
#
# `debug` is the one to reach for when a frame looks wrong. An outline that
# does not appear has four possible causes -- no depth, no normals, no mask, or
# a threshold -- and each debug view rules out one of them in one screenshot.
# Modes: look, edges, depth, normals, mask, lit, ramps.
#
# `oracle` is the one that keeps the two halves honest. tools/quantize.py and
# shaders/pixel_post.gdshader implement the same look twice, in two languages,
# and nothing but this check stops them drifting apart.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

LOOK="${LOOK:-look/default.json}"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
PROJECT="godot"

need_godot() {
	[ -x "$GODOT" ] || { echo "Godot not found at $GODOT -- set GODOT=/path/to/godot" >&2; exit 1; }
	# The look is generated into the project. Syncing every time costs
	# nothing and removes the entire class of "the shader is using the old
	# palette" confusion, which otherwise looks like a shader bug.
	python3 tools/sync_look.py --look "$LOOK" >/dev/null

	# Reimport whenever anything is newer than the class cache. Adding a new
	# `class_name` without this gives "Could not find type X in the current
	# scope", which reads as a code error and is not one -- the file is fine,
	# the engine has simply never been told it exists.
	#
	# Ask the no-cache case FIRST. With no cache yet, `find -newer` on a
	# missing file exits nonzero, `set -e` takes that as the script failing,
	# and the very first run dies silently before it can do the import that
	# would have fixed it.
	local cache="$PROJECT/.godot/global_script_class_cache.cfg"
	local stale=""
	if [ -f "$cache" ]; then
		stale="$(find "$PROJECT" -path "$PROJECT/.godot" -prune -o \
			\( -name '*.gd' -o -name '*.gdshader' -o -name '*.gdshaderinc' \
			   -o -name '*.tscn' -o -name '*.tres' -o -name '*.json' \) \
			-newer "$cache" -print -quit 2>/dev/null || true)"
	fi
	if [ ! -f "$cache" ] || [ -n "$stale" ]; then
		echo "reimporting (${stale:-cache missing} is newer than the class cache)..." >&2
		"$GODOT" --headless --path "$PROJECT" --import >/dev/null 2>&1 || true
	fi
}

debug_mode() {
	case "$1" in
	look) echo 0 ;; edges) echo 1 ;; depth) echo 2 ;;
	normals) echo 3 ;; mask) echo 4 ;; lit) echo 5 ;; ramps) echo 6 ;;
	contact) echo 7 ;; highlight) echo 8 ;;
	*) echo "unknown debug view '$1' (look edges depth normals mask lit ramps contact highlight)" >&2; exit 1 ;;
	esac
}

cmd="${1:-run}"
shift || true

case "$cmd" in
sync)
	exec python3 tools/sync_look.py --look "$LOOK" "$@"
	;;
run)
	need_godot
	exec "$GODOT" --path "$PROJECT" -- "$@"
	;;
shot)
	need_godot
	out="${1:-/tmp/pixel_forge.png}"; shift || true
	"$GODOT" --path "$PROJECT" -- --shot "$out" "$@"
	exec python3 tools/check_look.py --look "$LOOK" "$out"
	;;
debug)
	need_godot
	view="${1:-edges}"; shift || true
	out="/tmp/pf_${view}.png"
	"$GODOT" --path "$PROJECT" -- --shot "$out" --debug "$(debug_mode "$view")" "$@"
	echo "$out"
	;;
rigs)
	# ONE launch, one window. Looping Godot per rig opened and closed three
	# windows too fast to see anything, which made the tool useless for the
	# only thing it is for.
	need_godot
	"$GODOT" --path "$PROJECT" -- --rigs /tmp/pf
	python3 tools/check_look.py --look "$LOOK" -q \
		/tmp/pf_side_on.png /tmp/pf_three_quarter.png /tmp/pf_isometric.png
	python3 tools/sheet.py --out /tmp/pf_sheet.png --zoom "${ZOOM:-2}" \
		/tmp/pf_side_on.png /tmp/pf_three_quarter.png /tmp/pf_isometric.png
	echo
	echo "open /tmp/pf_sheet.png to look at all three"
	;;
bench)
	need_godot
	exec "$GODOT" --path "$PROJECT" -- --bench "$@"
	;;
motion)
	need_godot
	exec "$GODOT" --path "$PROJECT" -- --motion "$@"
	;;
anim)
	need_godot
	exec "$GODOT" --path "$PROJECT" -- --anim "$@"
	;;
normals)
	# The web-export question, measured rather than argued about.
	#
	# hint_normal_roughness_texture does not compile under Compatibility, which
	# is the renderer web exports use. hint_depth_texture does. So: render the
	# same frame with the buffer normals and with normals rebuilt from depth,
	# under Forward+ where both are available, and diff them. If the difference
	# is small the pipeline stops being Forward+ only.
	#
	# Three comparisons, because they fail differently. The normals themselves
	# say how good the reconstruction is. The edge view says whether the
	# outline pass still finds the same edges, which is the thing that actually
	# matters and is far more sensitive. The final frame says what a player
	# would see.
	need_godot
	# 0 the buffer, 1 the candidate, 3 the plain forward differences that
	# showed why the candidate has to pick its neighbours.
	for n in 0 1 3; do
		"$GODOT" --path "$PROJECT" -- --shot "/tmp/pf_n${n}_look.png" --normals "$n" >/dev/null
		"$GODOT" --path "$PROJECT" -- --shot "/tmp/pf_n${n}_edges.png" --debug 1 --normals "$n" >/dev/null
		"$GODOT" --path "$PROJECT" -- --shot "/tmp/pf_n${n}_norm.png" --debug 3 --normals "$n" >/dev/null
	done
	# The derivative variant, for its normals only. It cannot drive the outline
	# pass at all -- dFdx is a property of the fragment quad and cannot be
	# asked about a neighbour -- so there is no edge view to render for it.
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_n2_norm.png --debug 3 --normals 2 >/dev/null
	echo
	python3 tools/imdiff.py --mode vector --label "normals: buffer vs rebuilt from depth (taps)" \
		--a /tmp/pf_n0_norm.png --b /tmp/pf_n1_norm.png --out /tmp/pf_n_norm_diff.png
	echo
	python3 tools/imdiff.py --mode vector --label "normals: buffer vs rebuilt by derivatives" \
		--a /tmp/pf_n0_norm.png --b /tmp/pf_n2_norm.png
	echo
	python3 tools/imdiff.py --mode vector --label "normals: buffer vs plain forward differences" \
		--a /tmp/pf_n0_norm.png --b /tmp/pf_n3_norm.png
	echo
	# The comparison that decides it. Normal angles are forgiving -- 94% of a
	# frame can agree to within 5 degrees while every silhouette in it draws
	# twice, because the outline test is a threshold on the 1% that disagree.
	python3 tools/imdiff.py --mode binary --label "outline pass: plain forward differences" \
		--a /tmp/pf_n0_edges.png --b /tmp/pf_n3_edges.png
	echo
	python3 tools/imdiff.py --mode binary --label "outline pass: nearer neighbour per axis" \
		--a /tmp/pf_n0_edges.png --b /tmp/pf_n1_edges.png --out /tmp/pf_n_edge_diff.png
	echo
	python3 tools/imdiff.py --mode colour --label "the finished frame" \
		--a /tmp/pf_n0_look.png --b /tmp/pf_n1_look.png --out /tmp/pf_n_look_diff.png
	echo
	# And the rebuilt frame still has to obey the look on its own terms. A
	# reconstruction that moved every outline but kept the palette would pass
	# the check above and still be wrong, so check the palette too.
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_n1_look.png
	echo
	echo "open /tmp/pf_n_norm_diff.png /tmp/pf_n_edge_diff.png /tmp/pf_n_look_diff.png"
	;;
horizon)
	# How much sky a given angle actually puts in the frame.
	#
	# With an orthographic camera every ray is parallel, so a shallower angle
	# frames more sky AND slides the bottom edge of the picture under the
	# terrain -- the two have to move together, and the angle that fills a
	# frame with ground is geometry rather than taste. This renders the same
	# scene at several framings and puts them in one picture, so the choice can
	# be made by eye instead of by four edit-and-rerun cycles.
	#
	# ONE launch, like `rigs`, and for the same reason: a process per framing
	# opened and closed four windows too fast to look at, which made a tool
	# that exists only to be looked at useless.
	#
	# What it cannot fix: if the terrain's far edge ends inside the frame it
	# reads as a cut-off plane rather than a horizon, however much sky is above
	# it. That is a ridge height in blender/scenes.py, not a camera angle.
	need_godot
	scene="${1:-grove}"; shift || true
	steps="${1:-16:3.0,12:4.5,10:5.5,8:6.5}"
	python3 tools/sync_look.py --look "look/$scene.json" >/dev/null
	"$GODOT" --path "$PROJECT" -- --scene "$scene" \
		--horizon /tmp/pf_horizon --steps "$steps"
	shots=""
	for pair in ${steps//,/ }; do
		shots="$shots /tmp/pf_horizon_${pair%%:*}_${pair##*:}.png"
	done
	# shellcheck disable=SC2086
	python3 tools/sheet.py --out /tmp/pf_horizon.png --zoom 1 --columns 2 $shots
	echo
	echo "reading left to right, top to bottom:"
	i=0
	for pair in ${steps//,/ }; do
		case $i in
		0) where="top left    " ;; 1) where="top right   " ;;
		2) where="bottom left " ;; 3) where="bottom right" ;;
		*) where="panel $((i + 1))    " ;;
		esac
		echo "  $where  elevation ${pair%%:*} deg, target y ${pair##*:}"
		i=$((i + 1))
	done
	echo
	# Opened rather than suggested. Every other check writes a file and prints
	# the path because the file is evidence to keep; this one is a question
	# being asked of a person, and a question nobody is shown is not asked.
	if command -v open >/dev/null 2>&1; then
		open /tmp/pf_horizon.png
	else
		echo "open /tmp/pf_horizon.png"
	fi
	;;
newproject)
	# The acceptance test for the addon, and the one that decides whether it is
	# an addon at all.
	#
	# A brand-new project is built in /tmp from tools/newproject/, the addon
	# folder is installed into it, and NOTHING else is copied -- no look file,
	# no palette, no shader, no script. The scene is one PixelStage with two
	# meshes under it, each carrying a material name and nothing more. If the
	# frame that comes out obeys the addon's own default look, then starting
	# the next game costs installing one folder.
	need_godot
	# The addon's shipped defaults are generated, and a generated file that
	# nobody regenerates goes stale silently. Every look feature added after
	# they were first written -- ramps, the sky ramp, light-aware outlines --
	# was missing from them for exactly that reason, and this test passed the
	# whole time, because a frame rendered with half the look switched off is
	# still palette-exact. It just is not the look.
	python3 tools/sync_defaults.py --check || exit 1
	dest="${1:-/tmp/pf_newproject}"
	rm -rf "$dest"
	mkdir -p "$dest"
	cp tools/newproject/project.godot tools/newproject/main.tscn tools/newproject/shot.gd "$dest/"
	mkdir -p "$dest/addons"
	cp -R "$PROJECT/addons/pixel_forge" "$dest/addons/"
	echo "installed addons/pixel_forge into $dest and nothing else:"
	(cd "$dest" && find . -not -path "./addons/*" -not -path "./.godot/*" -type f | sort | sed 's/^/    /')
	"$GODOT" --headless --path "$dest" --import >/dev/null 2>&1 || true
	"$GODOT" --path "$dest" -- /tmp/pf_newproject.png
	echo
	# Judged against the addon's OWN default look, because that is the only
	# look this project has -- it never received one.
	python3 tools/check_look.py \
		--look "$PROJECT/addons/pixel_forge/defaults/look.json" /tmp/pf_newproject.png
	;;
compat)
	# How far a web export is from the desktop picture, measured rather than
	# guessed at. Compatibility is the renderer web builds use, and this runs
	# the SAME scene under both and reports the gap.
	#
	# It is expected to FAIL today, and the failure is the point: the shaders
	# compile and the frame renders, which they did not before the post shader
	# was split, but the picture is not the same picture. docs/web-export.md
	# says exactly which parts are solved and which are not.
	need_godot
	scene="${1:-grove}"; shift || true
	python3 tools/sync_look.py --look "look/$scene.json" >/dev/null
	"$GODOT" --path "$PROJECT" -- --scene "$scene" --shot "$PWD/renders/$scene.png" >/dev/null
	"$GODOT" --path "$PROJECT" --rendering-method gl_compatibility -- \
		--scene "$scene" --shot "/tmp/pf_compat_$scene.png" >/dev/null
	echo
	echo "-- does each frame obey the look on its own terms --"
	python3 tools/check_look.py --look "look/$scene.json" -q "renders/$scene.png" || true
	python3 tools/check_look.py --look "look/$scene.json" -q "/tmp/pf_compat_$scene.png" || true
	echo
	python3 tools/imdiff.py --mode colour --label "$scene: Forward+ vs Compatibility" \
		--a "renders/$scene.png" --b "/tmp/pf_compat_$scene.png" --tol 4 \
		--out /tmp/pf_compat_diff.png || true
	python3 tools/sheet.py --out /tmp/pf_compat_sheet.png --zoom 1 --columns 1 \
		"renders/$scene.png" "/tmp/pf_compat_$scene.png"
	echo
	echo "open /tmp/pf_compat_sheet.png -- top Forward+, bottom Compatibility"
	;;
oracle)
	need_godot
	# Atmosphere off on both sides: it needs the depth buffer, and the
	# reference is handed a finished colour frame with no depth in it. What
	# this check is for is the COLOUR pipeline -- hue shift, banding, snap --
	# which is where three separate implementations could drift apart.
	# Water out of the scene as well. It quantizes itself inside its own
	# shader and the python reference models no such surface, so leaving it in
	# compares the colour pipeline against something that was never run
	# through the colour pipeline.
	#
	# Ramps off for the same reason, and it is worth being explicit about it.
	# The reference is handed a finished colour frame and has no idea which
	# material any pixel came from, so a per-material ramp snap is not
	# something it could implement even in principle -- the id arrives through
	# the normal buffer, which only the GPU has. What this check can still
	# police is the colour pipeline the two halves DO share: hue shift,
	# dither, banding, and the nearest-entry search itself.
	# Contact shading off on both sides, for the same reason as atmosphere: it
	# is derived from the DEPTH buffer, and the reference is handed a finished
	# colour frame with no depth in it. A per-pixel occlusion test is not
	# something the python half could implement even in principle.
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_lit.png --debug 5 --no-atmosphere --no-water --no-ramps --no-contact >/dev/null
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_gpu.png --no-outlines --no-atmosphere --no-water --no-ramps --no-contact >/dev/null
	exec python3 tools/oracle.py --look "$LOOK" --lit /tmp/pf_lit.png --gpu /tmp/pf_gpu.png
	;;
look)
	exec python3 tools/check_look.py --look "$LOOK" "$@"
	;;
slots)
	# One object carrying several colours, which is how anybody who models
	# actually works.
	#
	# A chair with wooden legs and a fabric seat used to have to be two
	# separate Blender objects, because materials were assigned per
	# MeshInstance3D from the `thing__material` object name. That was never a
	# property of the look -- only of how this happened to assign -- and it is
	# the single most artificial thing the pipeline asked of a modeller.
	#
	# blender/make_chair.py builds ONE object with three slots. Two are named
	# after library materials and must resolve by name. The third is called
	# `some_metal_thing`, which no library has, and must resolve to the nearest
	# library material BY COLOUR -- the fallback that makes art from an asset
	# pack usable without a mapping table written by hand.
	#
	# There is no third path. Materials used to be read off the object's NAME
	# as `thing__material`, which is gone: a node name is the first thing
	# somebody renames, Godot mangles it on duplicate, and it meant this
	# repo's own assets took a route no imported asset ever would.
	need_godot
	[ -x "$BLENDER" ] || { echo "Blender not found at $BLENDER -- set BLENDER=/path/to/blender" >&2; exit 1; }
	"$BLENDER" --background --python blender/make_chair.py -- \
		--out godot/assets 2>&1 | grep pixel_forge
	"$GODOT" --headless --path "$PROJECT" --import >/dev/null 2>&1 || true
	python3 tools/gltf.py godot/assets/chair.glb
	echo
	"$GODOT" --path "$PROJECT" -- --asset res://assets/chair.glb \
		--rig three_quarter --shot /tmp/pf_chair.png 2>&1 \
		| grep -E "asset\]|pixel_forge\]" | tee /tmp/pf_slots.txt
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_chair.png
	python3 - <<-'EOF'
	import re, sys
	line = open("/tmp/pf_slots.txt").read()
	m = re.search(r"(\d+) surfaces -- (\d+) by material name, (\d+) by colour", line)
	if not m:
	    sys.exit("could not read the resolution counts")
	total, by_name, by_colour = (int(x) for x in m.groups())
	ok = True
	if total != 3:
	    print("FAIL: %d surfaces resolved, wanted 3 -- a slot got no material" % total); ok = False
	if by_name != 2:
	    print("FAIL: %d matched by material name, wanted 2 (wood, cloth)" % by_name); ok = False
	if by_colour != 1:
	    print("FAIL: %d matched by colour, wanted 1 (some_metal_thing)" % by_colour); ok = False
	if ok:
	    print("ok -- one object, three slots: two resolved by name and one by colour")
	sys.exit(0 if ok else 1)
	EOF
	;;
level)
	# Levels as ordinary Godot scenes, round-tripped.
	#
	# Level authoring was listed as unsolved for a long time -- scenes are
	# python run inside Blender, which is fine for a showcase one person
	# regenerates and useless for a game somebody wants to arrange by hand.
	# PackedScene already does it; what it needs is the two details that fail
	# quietly, which PixelLevel encapsulates.
	#
	# The check is the round trip. Build the demo scene, write it out, read it
	# back into a fresh run, and compare the frames. They have to match: a save
	# that loses a transform, flattens an instance or drops a material produces
	# a level that still renders, just not the one that was saved.
	#
	# Run on a showcase scene rather than the demo one, because the demo has
	# animated objects: the save captures them at rest and the render displaces
	# them on the first tick, so the two frames differ for a reason that has
	# nothing to do with saving. grove is 69 static meshes out of a glTF, which
	# is also what a real level looks like.
	need_godot
	python3 tools/sync_look.py --look look/grove.json >/dev/null
	"$GODOT" --path "$PROJECT" -- --scene grove --shot /tmp/pf_lvl_a.png \
		--save-level /tmp/pf_level.tscn
	"$GODOT" --path "$PROJECT" -- --scene grove --shot /tmp/pf_lvl_b.png \
		--load-level /tmp/pf_level.tscn
	echo
	python3 tools/imdiff.py --mode colour --label "built from code vs loaded from a .tscn" \
		--a /tmp/pf_lvl_a.png --b /tmp/pf_lvl_b.png --pass-at 1.0
	;;
texture)
	# The image-based material path: a motif that is DRAWN rather than
	# projected from world space.
	#
	# Everything else in this pipeline has no UVs on purpose, so this is the
	# one exception the asset contract allows -- a sign, a face, a decal -- and
	# it needs a check for the same reason the addon's defaults did: a feature
	# nothing exercises rots without anybody noticing. This one shipped with no
	# material using it, no documentation and no test, which is exactly how.
	#
	# Two questions, and the second is the one that matters. Is the frame still
	# palette-exact with an authored texture in it? And does switching the
	# texture off CHANGE the frame -- because if it does not, the sampler was
	# never reaching the shader and the first question was being answered by a
	# flat albedo.
	need_godot
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_tex_on.png --rig three_quarter >/dev/null
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_tex_off.png --rig three_quarter \
		--no-textures >/dev/null
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_tex_on.png
	echo
	python3 tools/imdiff.py --mode colour --label "the image path on vs off" \
		--a /tmp/pf_tex_off.png --b /tmp/pf_tex_on.png
	echo
	python3 - <<-'EOF'
	import sys; sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_tex_off.png"); b = png.read("/tmp/pf_tex_on.png")
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	if moved == 0:
	    print("DEAD: switching the texture off changed nothing. The sampler is")
	    print("not reaching the shader and the material is rendering its flat")
	    print("albedo -- which still passes the palette check.")
	    sys.exit(1)
	print("ok -- the authored texture reaches the frame (%d pixels depend on it)" % moved)
	EOF
	;;
defaults)
	# Regenerate the look, palette, materials and rigs the addon ships so that
	# it works in a project containing nothing else. Run after changing
	# look/default.json; `./check.sh newproject` fails if you forget.
	exec python3 tools/sync_defaults.py "$@"
	;;
pairing)
	# Is each look internally consistent -- does it aim the frame at colours
	# its own palette contains?
	#
	# This catches a class of bug that every other check is blind to, because
	# landing on the WRONG palette entry is still landing on a palette entry.
	# grove aimed its haze and its sky gradient at cool blues that appear
	# nowhere in its warm sky ramp, so the sky rendered in stone and water
	# colours and the distance fade read as grey patches; every frame passed
	# the palette check throughout.
	#
	# look/ also holds material libraries and scenes.json, which are not looks.
	# Picking the real ones by whether they HAVE a quantize block beats
	# matching on filename, which would quietly stop covering a look the day
	# somebody names one sensibly.
	ok=0
	for f in $(grep -l '"quantize"' look/*.json); do
		python3 tools/check_look.py --look "$f" --pairing || ok=1
	done
	exit "$ok"
	;;
torch)
	# A coloured light that can actually change a colour.
	#
	# A surface snaps within the run of palette entries its material named, so
	# before PixelLight a warm light could only make green grass a BRIGHTER
	# GREEN. The test is three renders of one scene: no light, the same light
	# naming no ramp, and the same light naming a warm one. The third has to
	# reach palette entries the second never touches, or the ramp is not doing
	# anything and the light is just a light.
	need_godot
	ramp="${1:-accent}"; shift || true
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --shot /tmp/pf_torch_off.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --torch "" --shot /tmp/pf_torch_plain.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --torch "$ramp" --shot /tmp/pf_torch_ramp.png >/dev/null
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_torch_ramp.png
	echo
	RAMP="$ramp" python3 - <<-'EOF'
	import json, os, sys
	sys.path.insert(0, "tools")
	import png
	want = os.environ["RAMP"]
	look = json.load(open("godot/look/look.json"))
	pal = [c.lstrip("#") for c in look["quantize"]["palette_colors"]]
	spans = {r["name"]: (r["start"], r["count"]) for r in look["quantize"]["palette_ramps"]}
	if want not in spans:
	    sys.exit("no ramp '%s' in the palette" % want)
	lo, n = spans[want]
	idx = {tuple(int(h[k:k+2], 16) for k in (0, 2, 4)): i for i, h in enumerate(pal)}
	def inramp(path):
	    img = png.read(path)
	    return sum(1 for i in range(0, len(img.px), 4)
	               if (j := idx.get(tuple(img.px[i:i+3]))) is not None and lo <= j < lo + n)
	off = inramp("/tmp/pf_torch_off.png")
	plain = inramp("/tmp/pf_torch_plain.png")
	ramped = inramp("/tmp/pf_torch_ramp.png")
	print("pixels landing in the '%s' ramp:" % want)
	print("  no light                %6d" % off)
	print("  light, naming no ramp   %6d" % plain)
	print("  light, naming '%s'%s%6d" % (want, " " * max(1, 10 - len(want)), ramped))
	if ramped <= plain:
	    print()
	    print("DEAD: naming the ramp reached no more of it than not naming it.")
	    print("The light is brightening within each surface's own ramp and the")
	    print("open-ramp search is not reaching the frame.")
	    sys.exit(1)
	print()
	print("ok -- naming the ramp put %d more pixels in it" % (ramped - plain))
	EOF
	python3 tools/sheet.py --out /tmp/pf_torch_sheet.png --zoom 1 --columns 1 \
		/tmp/pf_torch_off.png /tmp/pf_torch_plain.png /tmp/pf_torch_ramp.png >/dev/null
	echo "open /tmp/pf_torch_sheet.png -- no light, light, light naming a ramp"
	;;
emissive)
	# A surface that is its own light source, and the cone light.
	#
	# Two questions, and the second is the one that matters. Does an emissive
	# surface land on the bright end of its ramp and stay on-palette? And does
	# switching emission OFF change the frame -- because if it does not, the
	# uniform never reached the shader and the lamp was rendering its flat
	# albedo, which passes the palette check perfectly while glowing not at all.
	# That is exactly how the authored-texture path was found dead once before.
	need_godot
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --torch accent \
		--shot /tmp/pf_em_on.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --torch accent --no-emission \
		--shot /tmp/pf_em_off.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --spot accent \
		--shot /tmp/pf_spot.png >/dev/null
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_em_on.png /tmp/pf_spot.png
	echo
	python3 - <<-'EOF'
	import sys
	sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_em_off.png"); b = png.read("/tmp/pf_em_on.png")
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	if moved == 0:
	    print("DEAD: switching emission off changed nothing. The uniform is not")
	    print("reaching the shader and the lamp is rendering its flat albedo --")
	    print("which still passes the palette check.")
	    sys.exit(1)
	print("ok -- emission reaches the frame (%d pixels depend on it)" % moved)
	EOF
	python3 - <<-'EOF'
	import sys
	sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_em_on.png"); b = png.read("/tmp/pf_spot.png")
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	if moved == 0:
	    print("DEAD: the spot light renders the same frame as the point light.")
	    sys.exit(1)
	print("ok -- PixelSpotLight lands a different shape (%d pixels)" % moved)
	EOF
	python3 tools/sheet.py --out /tmp/pf_emissive_sheet.png --zoom 1 --columns 1 \
		/tmp/pf_em_off.png /tmp/pf_em_on.png /tmp/pf_spot.png >/dev/null
	echo "open /tmp/pf_emissive_sheet.png -- emission off, on, and the spot cone"
	;;
contact)
	# Contact shading: does it darken where forms MEET, and only there?
	#
	# The failure this catches is the one the first implementation had. Comparing
	# raw depths reports every surface tilted away from the camera as a crevice,
	# because on a tilted plane half of any ring genuinely is nearer -- it fired
	# on 32% of this frame and looked like solid grey slabs in the debug view.
	# A contact is a thin line, so the test is that it stays one.
	need_godot
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --shot /tmp/pf_ct_on.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --no-contact --shot /tmp/pf_ct_off.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --debug 7 --shot /tmp/pf_ct_dbg.png >/dev/null
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_ct_on.png
	echo
	python3 - <<-'EOF'
	import sys
	sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_ct_off.png"); b = png.read("/tmp/pf_ct_on.png")
	n = len(a.px) // 4
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	pct = moved * 100.0 / n
	print("contact shading moved %d of %d pixels (%.2f%%)" % (moved, n, pct))
	if moved == 0:
	    print("DEAD: switching it off changed nothing.")
	    sys.exit(1)
	if pct > 12.0:
	    print()
	    print("TOO MUCH: a contact is a thin line where two forms meet, and this")
	    print("is covering the frame. The classic cause is comparing raw DEPTHS")
	    print("instead of measuring against the pixel's own tangent plane: on a")
	    print("surface tilted away from the camera half of any sample ring is")
	    print("nearer, so every receding plane reads as a crevice.")
	    print("Look at ./check.sh debug contact -- slabs mean this, lines mean")
	    print("it is working.")
	    sys.exit(1)
	print("ok -- thin enough to be contacts rather than shading")
	EOF
	;;
cycle)
	# Palette cycling: the index stays and the COLOUR AT IT turns.
	#
	# Two things have to be true at once and they pull against each other. The
	# frame has to CHANGE over stepped time, or nothing is cycling -- and it has
	# to stay palette-exact at every step, because rotating within a ramp can
	# only ever land on another entry of that ramp, and if it does not then the
	# rotation is reaching outside the span.
	need_godot
	ramp="${1:-foliage}"; shift || true
	# The probe look is written into look/ rather than /tmp, because
	# sync_look.py resolves rigs/ and palettes/ RELATIVE TO THE LOOK FILE --
	# a look somewhere else has no rigs beside it and the sync dies on a path
	# that has nothing to do with what is being tested.
	probe="look/_cycle_probe.json"
	trap 'rm -f "$probe"; python3 tools/sync_look.py --look "$LOOK" >/dev/null 2>&1 || true' EXIT
	RAMP="$ramp" PROBE="$probe" python3 - <<-'EOF'
	import collections, json, os
	d = json.loads(open("look/default.json").read(),
	               object_pairs_hook=collections.OrderedDict)
	d["cycle"]["enabled"] = True
	d["cycle"]["ramp"] = os.environ["RAMP"]
	open(os.environ["PROBE"], "w").write(json.dumps(d, indent=2))
	EOF
	python3 tools/sync_look.py --look "$probe" >/dev/null
	for t in 0.0 0.25 0.5 0.75; do
		"$GODOT" --path "$PROJECT" -- --rig three_quarter --at "$t" \
			--shot "/tmp/pf_cyc_$t.png" >/dev/null
	done
	echo
	python3 tools/check_look.py --look "$probe" -q \
		/tmp/pf_cyc_0.0.png /tmp/pf_cyc_0.25.png /tmp/pf_cyc_0.5.png /tmp/pf_cyc_0.75.png
	echo
	python3 tools/imdiff.py --mode colour --label "cycling '$ramp': t=0.0 vs t=0.5" \
		--a /tmp/pf_cyc_0.0.png --b /tmp/pf_cyc_0.5.png
	echo
	python3 - <<-'EOF'
	import sys
	sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_cyc_0.0.png"); b = png.read("/tmp/pf_cyc_0.5.png")
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	if moved == 0:
	    print("DEAD: the frame is identical across cycle steps. Nothing is cycling.")
	    sys.exit(1)
	print("ok -- %d pixels turn with the clock, and every step is on-palette" % moved)
	EOF
	python3 tools/sheet.py --out /tmp/pf_cycle_sheet.png --zoom 1 --columns 2 \
		/tmp/pf_cyc_0.0.png /tmp/pf_cyc_0.25.png /tmp/pf_cyc_0.5.png /tmp/pf_cyc_0.75.png >/dev/null
	echo "open /tmp/pf_cycle_sheet.png -- four steps of the cycle"
	;;
highlight)
	# Discrete speculars: a hard SHAPE at the top of a form, not a gloss.
	#
	# Everything here is specular_disabled, because the roughness channel
	# carries the ramp id -- so without this every surface is perfectly matte
	# and wet stone, polished metal and an eye all read the same. The highlight
	# is a step UP the material's own ramp, so it is a palette colour with a
	# hard edge rather than a bright blob.
	need_godot
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --shot /tmp/pf_hl_on.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --no-specular --shot /tmp/pf_hl_off.png >/dev/null
	"$GODOT" --path "$PROJECT" -- --rig three_quarter --debug 8 --shot /tmp/pf_hl_dbg.png >/dev/null
	echo
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_hl_on.png
	echo
	python3 - <<-'EOF'
	import sys
	sys.path.insert(0, "tools")
	import png
	a = png.read("/tmp/pf_hl_off.png"); b = png.read("/tmp/pf_hl_on.png")
	n = len(a.px) // 4
	moved = sum(1 for i in range(0, len(a.px), 4) if a.px[i:i+3] != b.px[i:i+3])
	pct = moved * 100.0 / n
	print("highlights moved %d of %d pixels (%.2f%%)" % (moved, n, pct))
	if moved == 0:
	    print("DEAD: no material in the library has a `specular`, or it is not")
	    print("reaching the frame. The library is look/materials.json.")
	    sys.exit(1)
	if pct > 5.0:
	    print("TOO MUCH: a highlight is a few pixels at the top of a form, not a")
	    print("lit region. Raise `specular_tight` on the material.")
	    sys.exit(1)
	print("ok -- small enough to read as a highlight")
	EOF
	python3 tools/crop.py --in /tmp/pf_hl_on.png --out /tmp/pf_hl_zoom.png \
		--x 250 --y 120 --w 110 --h 70 --zoom 5 >/dev/null
	echo "open /tmp/pf_hl_zoom.png"
	;;
selftest)
	exec python3 tools/selftest.py "$@"
	;;
bands)
	# Where a frame actually lives in lightness, which is how posterize_range
	# gets chosen. Spend eight bands across 0..1 when the frame occupies
	# 0.42..0.53 and seven of them land where there is no image, which collapses
	# every object onto one or two colours and looks exactly like a bad palette.
	#
	# Wants the UNQUANTIZED frame -- the bands have not been cut yet, so asking
	# a finished frame where to cut them answers with where they were already
	# cut. `./check.sh debug lit` writes one.
	#
	# This tool existed and was reachable only by knowing it was there. The
	# look file's own _range_note tells you to run it, which is the one place
	# somebody would be standing when they need it, and the front door did not
	# have it.
	need_godot
	src="${1:-}"
	if [ -z "$src" ]; then
		src=/tmp/pf_lit.png
		"$GODOT" --path "$PROJECT" -- --shot "$src" --debug 5 >/dev/null
	fi
	exec python3 tools/levels.py "$src" "$@"
	;;
palette)
	exec python3 tools/palette.py --report "$@"
	;;
reduce)
	n="$1"; shift
	exec python3 tools/palette.py --reduce "$n" \
		--out "look/palettes/reduced_${n}.json" \
		--strip "look/palettes/reduced_${n}.png" \
		--lut "look/palettes/reduced_${n}_lut.png" "$@"
	;;
view)
	# Open a showcase scene in a window that STAYS OPEN, under its own look.
	# The scene picks the look -- running one under another scene's palette is
	# a thing worth being able to do on purpose and never by accident.
	need_godot
	scene="${1:-grove}"; shift || true
	[ -f "look/$scene.json" ] || { echo "no look for scene '$scene'" >&2; exit 1; }
	python3 tools/sync_look.py --look "look/$scene.json" >/dev/null
	exec "$GODOT" --path "$PROJECT" -- --scene "$scene" "$@"
	;;
character)
	# The character test, and the only asset in the repo with a skeleton.
	#
	# Two questions the handover names and nothing else here can answer. Does
	# skeletal animation survive being driven by the stepped clock -- or does
	# the skinning keep moving underneath it and leave the character sliding
	# through a world that steps? And does a silhouette still read at the size
	# a game actually draws one?
	#
	# Built rather than downloaded. A character pack would be more
	# representative and is the right SECOND test, but it arrives with UVs,
	# textures and materials this pipeline does not use, and a thing that looks
	# wrong for three reasons at once teaches nothing.
	need_godot
	[ -x "$BLENDER" ] || { echo "Blender not found at $BLENDER -- set BLENDER=/path/to/blender" >&2; exit 1; }
	"$BLENDER" --background --python blender/character.py -- \
		--out godot/assets 2>&1 | grep pixel_forge
	"$GODOT" --headless --path "$PROJECT" --import >/dev/null 2>&1 || true
	python3 tools/gltf.py godot/assets/walker.glb
	echo
	python3 tools/sync_look.py --look "$LOOK" >/dev/null
	echo "-- does the animation actually step --"
	"$GODOT" --path "$PROJECT" -- --anim --scene walker 2>&1 | grep "anim\]"
	echo
	echo "-- one walk cycle, at full size and at half --"
	for i in 0 1 2 3 4 5; do
		t="$(python3 -c "print(f'{$i/6.0:.4f}')")"
		"$GODOT" --path "$PROJECT" -- --scene walker --at "$t" \
			--shot "/tmp/pf_pose_$i.png" >/dev/null
		"$GODOT" --path "$PROJECT" -- --scene walker --scale 0.5 --at "$t" \
			--shot "/tmp/pf_sm_$i.png" >/dev/null
		python3 tools/crop.py --in "/tmp/pf_pose_$i.png" --out "/tmp/pf_poz_$i.png" \
			--x 140 --y 58 --w 40 --h 64 --zoom 5 >/dev/null
		python3 tools/crop.py --in "/tmp/pf_sm_$i.png" --out "/tmp/pf_smz_$i.png" \
			--x 70 --y 29 --w 20 --h 32 --zoom 10 >/dev/null
	done
	python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_pose_0.png /tmp/pf_sm_0.png
	python3 tools/figure.py /tmp/pf_pose_0.png /tmp/pf_sm_0.png
	python3 tools/sheet.py --out /tmp/pf_walkcycle.png --zoom 1 --columns 6 \
		/tmp/pf_poz_0.png /tmp/pf_poz_1.png /tmp/pf_poz_2.png \
		/tmp/pf_poz_3.png /tmp/pf_poz_4.png /tmp/pf_poz_5.png >/dev/null
	python3 tools/sheet.py --out /tmp/pf_walksmall.png --zoom 1 --columns 6 \
		/tmp/pf_smz_0.png /tmp/pf_smz_1.png /tmp/pf_smz_2.png \
		/tmp/pf_smz_3.png /tmp/pf_smz_4.png /tmp/pf_smz_5.png >/dev/null
	echo
	if command -v open >/dev/null 2>&1; then
		open /tmp/pf_walkcycle.png /tmp/pf_walksmall.png
	else
		echo "open /tmp/pf_walkcycle.png /tmp/pf_walksmall.png"
	fi
	;;
showcase)
	# Build both showcase scenes in Blender, render each under its OWN look,
	# and check each against the palette it was authored for.
	need_godot
	[ -x "$BLENDER" ] || { echo "Blender not found at $BLENDER -- set BLENDER=/path/to/blender" >&2; exit 1; }
	for s in grove mare; do
		"$BLENDER" --background --python blender/make_scene.py -- \
			--scene "$s" --out godot/assets 2>&1 | grep pixel_forge
	done
	"$GODOT" --headless --path "$PROJECT" --import >/dev/null 2>&1 || true
	for s in grove mare; do
		python3 tools/sync_look.py --look "look/$s.json" >/dev/null
		# Absolute. Godot resolves a bare relative path against the project,
		# not against the shell, so a relative one reports success and writes
		# somewhere nobody looks.
		"$GODOT" --path "$PROJECT" -- --scene "$s" --shot "$PWD/renders/$s.png"
		python3 tools/check_look.py --look "look/$s.json" -q "renders/$s.png"
	done
	python3 tools/sheet.py --out renders/showcase.png --zoom 1 --columns 1 \
		renders/grove.png renders/mare.png
	echo
	echo "renders/grove.png  renders/mare.png  renders/showcase.png"
	;;
scales)
	# Same world, same framing, three pixel densities -- cropped to matched
	# display sizes so the only visible difference is how big a pixel is.
	need_godot
	for s in 0.5 1.0 2.0; do
		"$GODOT" --path "$PROJECT" -- --rig three_quarter --scale "$s" \
			--shot "/tmp/pf_scale_$s.png"
	done
	python3 tools/crop.py --in /tmp/pf_scale_0.5.png --out /tmp/pf_c05.png \
		--x 110 --y 68 --w 70 --h 30 --zoom 8
	python3 tools/crop.py --in /tmp/pf_scale_1.0.png --out /tmp/pf_c10.png \
		--x 220 --y 136 --w 140 --h 60 --zoom 4
	python3 tools/crop.py --in /tmp/pf_scale_2.0.png --out /tmp/pf_c20.png \
		--x 440 --y 272 --w 280 --h 120 --zoom 2
	exec python3 tools/sheet.py --out /tmp/pf_scales.png --zoom 1 --columns 1 \
		/tmp/pf_c05.png /tmp/pf_c10.png /tmp/pf_c20.png
	;;
zoom)
	src="$1"; shift
	exec python3 tools/crop.py --in "$src" --out /tmp/pf_zoom.png \
		--x "${1:-0}" --y "${2:-0}" --w "${3:-64}" --h "${4:-64}" --zoom "${5:-4}"
	;;
*)
	sed -n '2,30p' "$0"
	exit 1
	;;
esac
