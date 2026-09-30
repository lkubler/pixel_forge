#!/usr/bin/env bash
# The way into this repo. Everything here runs on a stock python3 -- no pip, no
# Blender, no Godot -- except `bake`, which is the one step that needs Blender.
#
#   ./check.sh selftest            # render a scene, quantize it, prove the chain
#   ./check.sh look out/selftest.png       # does a drawing obey the look
#   ./check.sh look ../mygame/sprites      # ...or a whole folder of them
#   ./check.sh palette ../greenhouse_idle/sprites    # what colours is this made of
#   ./check.sh reduce 32 ../greenhouse_idle/sprites  # ...cut down to a palette
#   ./check.sh bake scene.blend side_on shed         # needs Blender
#   ./check.sh quantize out/raw/shed                 # ...and the half after it
#
# `selftest` is the one to reach for when a render looks wrong. It exercises
# every step after the camera against a scene it makes up itself, so a green
# selftest and a bad render means the problem is in the .blend, and a red
# selftest means it never was.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

LOOK="${LOOK:-look/default.json}"
BLENDER="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
cmd="${1:-selftest}"
shift || true

case "$cmd" in
selftest)
	exec python3 tools/selftest.py "$@"
	;;
look)
	exec python3 tools/check_look.py --look "$LOOK" "$@"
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
bake)
	blend="$1"; rig="${2:-side_on}"; name="${3:-bake}"
	if [ ! -x "$BLENDER" ]; then
		echo "Blender not found at $BLENDER -- set BLENDER=/path/to/blender" >&2
		exit 1
	fi
	exec "$BLENDER" --background "$blend" --python blender/bake.py -- \
		--look "$LOOK" --rig "$rig" --name "$name" --out out/raw
	;;
quantize)
	# Blender's file output appends a frame number, so the passes are
	# <name>_diffuse_0001.png and not <name>_diffuse.png. Glob rather than
	# guess -- getting this wrong reports "no such file" for a bake that
	# worked perfectly.
	base="$1"; shift
	d=$(ls "${base}"_diffuse*.png 2>/dev/null | head -1)
	z=$(ls "${base}"_depth*.png 2>/dev/null | head -1)
	n=$(ls "${base}"_normal*.png 2>/dev/null | head -1)
	[ -n "$d" ] || { echo "no diffuse pass matching ${base}_diffuse*.png" >&2; exit 1; }
	exec python3 tools/quantize.py --look "$LOOK" \
		--diffuse "$d" ${z:+--depth "$z"} ${n:+--normal "$n"} \
		--out "out/$(basename "$base").png" "$@"
	;;
normals)
	base="$1"; rig="${2:-side_on}"
	n=$(ls "${base}"_normal*.png 2>/dev/null | head -1)
	[ -n "$n" ] || { echo "no normal pass matching ${base}_normal*.png" >&2; exit 1; }
	exec python3 tools/normalmap.py --rig "look/rigs/${rig}.json" \
		--in "$n" --out "out/$(basename "$base")_n.png"
	;;
*)
	sed -n '2,20p' "$0"
	exit 1
	;;
esac
