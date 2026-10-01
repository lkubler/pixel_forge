#!/usr/bin/env bash
# The way into this repo.
#
#   ./check.sh sync                  # push look/ into the Godot project
#   ./check.sh run                   # play the demo, and LOOK at it. The window
#                                    #   stays open: 1-6 debug views, R rig,
#                                    #   O outlines, Q quantize, S snap,
#                                    #   P sub-pixel, arrows pan, Esc quit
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
#   ./check.sh look /tmp/a.png       # does a frame obey the look
#   ./check.sh selftest              # the reference chain, no GPU needed
#   ./check.sh palette ../greenhouse_idle/sprites    # what colours is art made of
#   ./check.sh reduce 32 <paths>     # ...cut them down to a palette
#   ./check.sh zoom /tmp/a.png 160 60 100 70         # look at a detail
#   ./check.sh scales                # the same scene at three pixel densities
#   ./check.sh view grove            # OPEN a showcase scene in a window that
#   ./check.sh view mare             #   stays open, under its own look
#   ./check.sh showcase              # build both Blender scenes, render to
#                                    #   renders/, and check each against its look
#
# BLENDER=/path/to/blender if it is not in /Applications. LOOK=look/grove.json
# picks a different look for any of the other commands.
#
# `debug` is the one to reach for when a frame looks wrong. An outline that
# does not appear has four possible causes -- no depth, no normals, no mask, or
# a threshold -- and each debug view rules out one of them in one screenshot.
# Modes: look, edges, depth, normals, mask, lit.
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
	normals) echo 3 ;; mask) echo 4 ;; lit) echo 5 ;;
	*) echo "unknown debug view '$1' (look edges depth normals mask lit)" >&2; exit 1 ;;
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
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_lit.png --debug 5 --no-atmosphere --no-water >/dev/null
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_gpu.png --no-outlines --no-atmosphere --no-water >/dev/null
	exec python3 tools/oracle.py --look "$LOOK" --lit /tmp/pf_lit.png --gpu /tmp/pf_gpu.png
	;;
look)
	exec python3 tools/check_look.py --look "$LOOK" "$@"
	;;
selftest)
	exec python3 tools/selftest.py "$@"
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
