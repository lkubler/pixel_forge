#!/usr/bin/env python3
"""What is actually inside a .glb. Standard library only.

Written because an export that produces a STATUE succeeds. Blender's glTF
exporter applies modifiers when asked to, and applying an Armature modifier
bakes the rest pose into the mesh and discards the rig -- the file is written,
the exporter reports no error, Godot loads it, and the character simply never
moves. Nothing in that chain says anything is wrong.

So this reports what a file contains rather than whether it was written:
meshes, skins, joints, animations and how long they run. If you asked for a
rigged character and the skins count is 0, you have a statue.

  python3 tools/gltf.py godot/assets/walker.glb
"""

import argparse
import json
import os
import struct
import sys


def read_json_chunk(path):
    """The JSON chunk of a binary glTF, without unpacking the buffers."""
    with open(path, "rb") as f:
        magic, version, _length = struct.unpack("<III", f.read(12))
        if magic != 0x46546C67:          # 'glTF'
            sys.exit("%s is not a binary glTF (bad magic)" % path)
        if version != 2:
            sys.exit("%s is glTF version %d; this reads version 2" % (path, version))
        chunk_len, chunk_type = struct.unpack("<II", f.read(8))
        if chunk_type != 0x4E4F534A:     # 'JSON'
            sys.exit("%s has no JSON chunk first, which glTF 2 requires" % path)
        return json.loads(f.read(chunk_len).decode("utf-8"))


def report(path, verbose=False):
    g = read_json_chunk(path)
    meshes = g.get("meshes", [])
    skins = g.get("skins", [])
    anims = g.get("animations", [])
    nodes = g.get("nodes", [])
    accessors = g.get("accessors", [])

    print("%s  (%.0f KB)" % (os.path.basename(path), os.path.getsize(path) / 1024.0))
    print("  nodes        %d" % len(nodes))
    print("  meshes       %d" % len(meshes))
    print("  skins        %d%s" % (len(skins), "   <- NO RIG: this is a statue" if not skins else ""))
    for s in skins:
        print("    '%s'  %d joints" % (s.get("name", "?"), len(s.get("joints", []))))

    print("  animations   %d%s" % (len(anims), "   <- nothing to play" if not anims else ""))
    for a in anims:
        # An animation's length is the largest input (time) accessor max it
        # samples. The accessor carries min/max, so no buffer has to be read.
        longest = 0.0
        for sampler in a.get("samplers", []):
            acc = accessors[sampler["input"]]
            if acc.get("max"):
                longest = max(longest, float(acc["max"][0]))
        print("    '%s'  %d channels, %.3f s" % (a.get("name", "?"),
                                                 len(a.get("channels", [])), longest))
        if verbose:
            targets = {}
            for ch in a.get("channels", []):
                t = ch.get("target", {})
                name = nodes[t["node"]].get("name", "?") if "node" in t else "?"
                targets.setdefault(name, []).append(t.get("path", "?"))
            for name in sorted(targets):
                print("      %-12s %s" % (name, ",".join(sorted(set(targets[name])))))

    # Materials are expected now, but only for their NAMES. The look decides
    # what a name means; a glTF material's colour is read only as a last-resort
    # hint when its name is one the library does not have.
    mats = g.get("materials", [])
    if mats:
        print("  materials    %d   (read for their names: %s)"
              % (len(mats), ", ".join(m.get("name", "?") for m in mats[:6])))
    named = [n.get("name", "") for n in nodes if "__" in n.get("name", "")]
    if named:
        print("  name__material nodes  %d  e.g. %s" % (len(named), named[0]))
    return 0 if (skins and anims) or not skins else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+")
    ap.add_argument("-v", "--verbose", action="store_true",
                    help="list which node each animation channel drives")
    args = ap.parse_args()
    for p in args.paths:
        report(p, args.verbose)
    return 0


if __name__ == "__main__":
    sys.exit(main())
