#!/usr/bin/env bash
# The way into this repo.
#
#   ./check.sh sync                  # push look/ into the Godot project
#   ./check.sh run                   # play the demo scene
#   ./check.sh shot /tmp/a.png       # ...and a picture of it
#   ./check.sh shot /tmp/a.png --rig isometric      # the same scene, turned
#   ./check.sh debug edges           # what the outline pass is finding
#   ./check.sh debug mask            # ...and which objects are allowed one
#   ./check.sh rigs                  # every rig, one shot each, all checked
#   ./check.sh oracle                # does the GLSL agree with the python
#   ./check.sh look /tmp/a.png       # does a frame obey the look
#   ./check.sh selftest              # the reference chain, no GPU needed
#   ./check.sh palette ../greenhouse_idle/sprites    # what colours is art made of
#   ./check.sh reduce 32 <paths>     # ...cut them down to a palette
#   ./check.sh zoom /tmp/a.png 160 60 100 70         # look at a detail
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
PROJECT="godot"

need_godot() {
	[ -x "$GODOT" ] || { echo "Godot not found at $GODOT -- set GODOT=/path/to/godot" >&2; exit 1; }
	# The look is generated into the project. Syncing every time costs
	# nothing and removes the entire class of "the shader is using the old
	# palette" confusion, which otherwise looks like a shader bug.
	python3 tools/sync_look.py --look "$LOOK" >/dev/null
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
	need_godot
	for r in look/rigs/*.json; do
		name="$(basename "$r" .json)"
		"$GODOT" --path "$PROJECT" -- --rig "$name" --shot "/tmp/pf_${name}.png"
	done
	exec python3 tools/check_look.py --look "$LOOK" -q /tmp/pf_side_on.png \
		/tmp/pf_three_quarter.png /tmp/pf_isometric.png
	;;
oracle)
	need_godot
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_lit.png --debug 5 >/dev/null
	"$GODOT" --path "$PROJECT" -- --shot /tmp/pf_gpu.png --no-outlines >/dev/null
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
