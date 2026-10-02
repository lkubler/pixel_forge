"""A rigged, walking humanoid, built from nothing. Runs inside Blender.

This exists to answer the one question the pipeline has never been asked:
does a SKELETALLY ANIMATED character work here, and is it readable at the size
a game would actually draw it?

Everything else in this repo is static geometry. The two specific risks the
handover names are that animation driven by the stepped clock might fight the
skinning, and that a silhouette at roughly 30 pixels tall might not read at
all. Neither can be answered by looking at a tree.

Generated rather than downloaded on purpose. A free character pack would be
more representative and is the right second test -- `--gltf <file>` in the
Godot harness loads one -- but it would also arrive with UVs, textures and a
material setup this pipeline deliberately does not use, which makes it a bad
FIRST test: a thing that looks wrong for three reasons at once teaches nothing.
This one is flat-shaded boxes with a material name, exactly like every other
asset here, so anything that goes wrong is the animation.

  blender --background --python blender/character.py -- --out godot/assets
"""

import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common

# Roughly human proportions, 1.8 units tall. At 32 px per unit that draws 58
# pixels; at authoring scale 0.5 it draws 29, which is the size the handover
# asks about.
HEIGHT = 1.8

# (name, head, tail, parent) in Blender's Z-up world, metres.
BONES = [
    ("hips",      (0.0, 0.0, 0.92), (0.0, 0.0, 1.06), None),
    ("spine",     (0.0, 0.0, 1.06), (0.0, 0.0, 1.42), "hips"),
    ("head",      (0.0, 0.0, 1.42), (0.0, 0.0, 1.75), "spine"),
    ("arm_L",     (0.22, 0.0, 1.38), (0.30, 0.0, 1.06), "spine"),
    ("forearm_L", (0.30, 0.0, 1.06), (0.32, 0.0, 0.78), "arm_L"),
    ("arm_R",     (-0.22, 0.0, 1.38), (-0.30, 0.0, 1.06), "spine"),
    ("forearm_R", (-0.30, 0.0, 1.06), (-0.32, 0.0, 0.78), "arm_R"),
    ("thigh_L",   (0.11, 0.0, 0.92), (0.12, 0.0, 0.50), "hips"),
    ("shin_L",    (0.12, 0.0, 0.50), (0.12, 0.0, 0.06), "thigh_L"),
    ("thigh_R",   (-0.11, 0.0, 0.92), (-0.12, 0.0, 0.50), "hips"),
    ("shin_R",    (-0.12, 0.0, 0.50), (-0.12, 0.0, 0.06), "thigh_R"),
]

# One box per bone, rigidly weighted to it. Rigid weights rather than automatic
# ones because a pixel-art character at 30px has no room for a soft deform --
# and because a hard crease at every joint is exactly what the outline pass
# wants to find. (bone, size, centre)
PARTS = [
    ("hips",      (0.34, 0.20, 0.18), (0.0, 0.0, 0.99)),
    ("spine",     (0.40, 0.22, 0.38), (0.0, 0.0, 1.24)),
    ("head",      (0.26, 0.24, 0.28), (0.0, 0.0, 1.58)),
    ("arm_L",     (0.11, 0.12, 0.34), (0.26, 0.0, 1.22)),
    ("forearm_L", (0.10, 0.10, 0.30), (0.31, 0.0, 0.92)),
    ("arm_R",     (0.11, 0.12, 0.34), (-0.26, 0.0, 1.22)),
    ("forearm_R", (0.10, 0.10, 0.30), (-0.31, 0.0, 0.92)),
    ("thigh_L",   (0.15, 0.16, 0.44), (0.115, 0.0, 0.71)),
    ("shin_L",    (0.13, 0.14, 0.46), (0.12, 0.0, 0.28)),
    ("thigh_R",   (0.15, 0.16, 0.44), (-0.115, 0.0, 0.71)),
    ("shin_R",    (0.13, 0.14, 0.46), (-0.12, 0.0, 0.28)),
]

FRAMES = 24          # one full walk cycle
SWING = math.radians(34.0)


def build_armature():
    arm = bpy.data.armatures.new("rig")
    obj = bpy.data.objects.new("rig", arm)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    for name, head, tail, parent in BONES:
        b = arm.edit_bones.new(name)
        b.head = head
        b.tail = tail
        if parent:
            b.parent = arm.edit_bones[parent]
            b.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def skin(rig):
    """One box per bone, every vertex weighted 1.0 to that bone."""
    for bone, size, loc in PARTS:
        obj = common.box(bone, "clay", size, loc)
        group = obj.vertex_groups.new(name=bone)
        group.add(range(len(obj.data.vertices)), 1.0, "REPLACE")
        obj.parent = rig
        mod = obj.modifiers.new("Armature", "ARMATURE")
        mod.object = rig


def walk(rig):
    """A walk cycle, keyframed on the pose bones.

    Deliberately four poses rather than a smooth curve. The clock this will be
    played back on steps at 12fps, so anything finer than that is detail the
    runtime is going to throw away -- and authoring to the grid you will be
    sampled on is the same discipline as the texel lock.
    """
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"

    # Ask for linear keys as they are INSERTED rather than fixing the curves
    # afterwards. Blender 4.4 moved actions to layers and slots, so the old
    # action.fcurves is gone and walking the new structure means knowing which
    # slot a rig landed in -- a lot of version-specific code to set something
    # the insert can be told in one line.

    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"

    def key(frame, bone, rx):
        pb = rig.pose.bones[bone]
        pb.rotation_euler = (rx, 0.0, 0.0)
        pb.keyframe_insert("rotation_euler", frame=frame)

    for i in range(FRAMES + 1):
        f = i + 1
        t = (i / float(FRAMES)) * math.tau
        s = math.sin(t)
        # Legs opposed, arms opposed to the legs, knees bending only on the
        # backswing so the figure does not read as wading.
        key(f, "thigh_L", SWING * s)
        key(f, "thigh_R", -SWING * s)
        key(f, "shin_L", -max(0.0, -s) * SWING * 1.1)
        key(f, "shin_R", -max(0.0, s) * SWING * 1.1)
        key(f, "arm_L", -SWING * 0.7 * s)
        key(f, "arm_R", SWING * 0.7 * s)
        key(f, "forearm_L", -abs(s) * SWING * 0.3)
        key(f, "forearm_R", -abs(s) * SWING * 0.3)
        # A little vertical bob, twice per cycle -- the body rises as each leg
        # passes under it. Without it a walk reads as a skater.
        pb = rig.pose.bones["hips"]
        pb.location = (0.0, 0.0, abs(s) * 0.035)
        pb.keyframe_insert("location", frame=f)

    bpy.ops.object.mode_set(mode="OBJECT")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = "godot/assets"
    if "--out" in argv:
        out = argv[argv.index("--out") + 1]

    common.clear()
    bpy.context.scene.frame_start = 1
    bpy.context.scene.frame_end = FRAMES + 1

    rig = build_armature()
    skin(rig)
    walk(rig)

    path = os.path.join(os.path.abspath(out), "walker.glb")
    # export_apply must be OFF here, unlike the static scenes. It applies
    # modifiers, and applying an Armature modifier bakes the rest pose into the
    # mesh and throws the rig away -- the export then succeeds, and the
    # character arrives in Godot as a statue.
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB",
        export_apply=False, export_materials="EXPORT",
        export_cameras=False, export_lights=False,
        export_animations=True, export_skins=True,
        export_yup=True)
    print("[pixel_forge] exported %s (%d bones, %d parts, %d frames)"
          % (path, len(BONES), len(PARTS), FRAMES))


if __name__ == "__main__":
    main()
