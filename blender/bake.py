#!/usr/bin/env python3
"""Render a .blend to the three passes the pipeline eats. Runs inside Blender.

  blender --background scene.blend --python blender/bake.py -- \
      --look look/default.json --rig side_on --name shed --out out/raw

It touches the render settings, the camera and the compositor, and nothing
else: the .blend owns the geometry and the materials, the look file owns
everything about how they are photographed. That split is what lets one scene
produce a Noita frame and an isometric one without being edited, and what lets
two different games share a look without sharing a single asset.

NOT YET RUN AGAINST A REAL BLENDER -- see VERIFY.md. The arithmetic downstream
of it is tested; this file is the part that still has to be sat down with.
"""

import json
import math
import os
import sys

try:
    import bpy
except ImportError:
    sys.exit("bake.py runs inside Blender:\n"
             "  blender --background scene.blend --python blender/bake.py -- --help")


def argv_after_ddash():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def forward_vector(elevation_deg, azimuth_deg):
    """Where a camera at this rig is looking, in world space.

    Blender's camera looks down its own -Z, and an unrotated camera therefore
    points straight at the floor. Elevation 0 -- straight on, the Noita view --
    is a 90 degree rotation about X, not 0, which is the sign error to expect
    first if a render comes out looking at the ceiling.
    """
    theta = math.radians(90.0 - elevation_deg)
    phi = math.radians(azimuth_deg)
    return (-math.sin(theta) * math.sin(phi),
            math.sin(theta) * math.cos(phi),
            -math.cos(theta))


def setup_render(scene, look, rig):
    r = scene.render
    cfg = look["render"]
    ss = cfg.get("supersample", 1)
    w, h = rig["frame_px"]

    r.resolution_x = w * ss
    r.resolution_y = h * ss
    r.resolution_percentage = 100
    r.film_transparent = True

    # The single biggest reason 3D-to-pixel-art comes out mushy. Blender's
    # reconstruction filter defaults to 1.5px: every sample is smeared across
    # its neighbours before it is ever written, so the downsample is averaging
    # something already blurred and no amount of care later gets the edge back.
    r.filter_size = cfg.get("filter_size", 0.01)

    # Standard, not AgX. A view transform regrades the image on the way out, so
    # the colour that reaches the PNG is not the colour anybody authored and
    # the palette snap is guessing at a curve instead of matching a colour.
    scene.view_settings.view_transform = cfg.get("view_transform", "Standard")
    scene.view_settings.look = "None"

    engine = cfg.get("engine", "CYCLES")
    r.engine = engine
    if engine == "CYCLES":
        scene.cycles.samples = cfg.get("samples", 64)
        scene.cycles.use_denoising = False   # a denoiser invents colours

    vl = scene.view_layers[0]
    vl.use_pass_combined = True
    vl.use_pass_normal = True
    vl.use_pass_z = True


def setup_camera(scene, look, rig):
    ppu = look["authoring"]["pixels_per_unit"]
    w, h = rig["frame_px"]

    cam = scene.camera
    if cam is None:
        data = bpy.data.cameras.new("pixel_forge_cam")
        cam = bpy.data.objects.new("pixel_forge_cam", data)
        scene.collection.objects.link(cam)
        scene.camera = cam

    cam.data.type = "ORTHO"
    # ortho_scale is the width of the LONGER side in Blender units, whichever
    # side that is -- not always x. Get this backwards on a portrait frame and
    # everything renders at the wrong scale with nothing obviously wrong.
    cam.data.ortho_scale = max(w, h) / float(ppu)
    cam.data.clip_start = 0.001
    cam.data.clip_end = rig.get("depth_far", 100.0) * 2.0

    cam.rotation_euler = (math.radians(90.0 - rig["elevation_deg"]),
                          math.radians(rig.get("roll_deg", 0.0)),
                          math.radians(rig["azimuth_deg"]))

    focus = rig.get("focus", [0.0, 0.0, 0.0])
    dist = rig.get("distance", rig.get("depth_far", 16.0) * 0.5)
    fwd = forward_vector(rig["elevation_deg"], rig["azimuth_deg"])
    pos = [focus[i] - fwd[i] * dist for i in range(3)]

    if rig.get("snap") == "pixel":
        # A camera parked between pixels makes every edge in the frame land
        # half in one pixel and half in the next, which reads as a soft render
        # that no filter setting will fix. Snap the position to whole
        # authoring pixels.
        step = 1.0 / ppu
        pos = [round(p / step) * step for p in pos]
    cam.location = pos
    return cam


def setup_lights(scene, look, cam):
    """The key and fill out of the look file, parented to the camera.

    Parenting is the decision that makes a look a look. Lights fixed in world
    space mean a rig change relights the scene, so the isometric render of a
    prop no longer matches the side-on one and neither matches the next game.
    Carried by the camera, the light rig is a property of the BRAND rather
    than of the scene, which is what point six was asking for.
    """
    for name, cfg in (("key", look["light"]["key"]), ("fill", look["light"]["fill"])):
        obj_name = "pixel_forge_%s" % name
        obj = bpy.data.objects.get(obj_name)
        if obj is None:
            data = bpy.data.lights.new(obj_name, type="SUN")
            obj = bpy.data.objects.new(obj_name, data)
            scene.collection.objects.link(obj)
        obj.data.energy = cfg["energy"]
        obj.data.color = tuple(int(cfg["color"].lstrip("#")[i:i + 2], 16) / 255.0
                               for i in (0, 2, 4))
        obj.data.angle = math.radians(cfg.get("softness_deg", 2.0))
        obj.parent = cam
        obj.matrix_parent_inverse.identity()
        # A sun shines down its own -Z, same as a camera looks down its own -Z,
        # so the camera's own convention applies unchanged.
        obj.rotation_euler = (math.radians(90.0 - cfg["elevation_deg"]), 0.0,
                              math.radians(cfg["azimuth_deg"]))

    world = scene.world or bpy.data.worlds.new("pixel_forge_world")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        amb = look["light"]["ambient"].lstrip("#")
        bg.inputs[0].default_value = tuple(
            int(amb[i:i + 2], 16) / 255.0 for i in (0, 2, 4)) + (1.0,)
        bg.inputs[1].default_value = 1.0


def setup_compositor(scene, rig, outdir, name):
    scene.use_nodes = True
    tree = scene.node_tree
    tree.nodes.clear()

    rl = tree.nodes.new("CompositorNodeRLayers")
    rl.location = (0, 0)

    out = tree.nodes.new("CompositorNodeOutputFile")
    out.location = (600, 0)
    out.base_path = outdir
    out.file_slots.clear()

    def slot(label, depth, color_mode):
        out.file_slots.new(label)
        s = out.file_slots[-1]
        s.path = "%s_%s_" % (name, label)
        s.use_node_format = False
        s.format.file_format = "PNG"
        s.format.color_depth = depth
        s.format.color_mode = color_mode
        s.format.compression = 0
        return out.inputs[-1]

    tree.links.new(rl.outputs["Image"], slot("diffuse", "8", "RGBA"))
    tree.links.new(rl.outputs["Normal"], slot("normal", "8", "RGB"))

    # Z comes out in Blender units and runs to infinity where nothing was hit.
    # Map Range folds it onto 0..1 across the rig's own near/far and clamps the
    # background to 1, which is what the outline pass is written against.
    mr = tree.nodes.new("CompositorNodeMapRange")
    mr.location = (300, -300)
    mr.inputs["From Min"].default_value = rig["depth_near"]
    mr.inputs["From Max"].default_value = rig["depth_far"]
    mr.inputs["To Min"].default_value = 0.0
    mr.inputs["To Max"].default_value = 1.0
    mr.use_clamp = True
    tree.links.new(rl.outputs["Depth"], mr.inputs["Value"])
    tree.links.new(mr.outputs["Value"], slot("depth", "16", "BW"))


def main():
    import argparse
    ap = argparse.ArgumentParser(prog="bake.py", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--look", required=True)
    ap.add_argument("--rig", required=True, help="a name in look/rigs/, or a path")
    ap.add_argument("--name", default="bake", help="prefix for the written passes")
    ap.add_argument("--out", default="out/raw")
    ap.add_argument("--no-lights", action="store_true",
                    help="leave the .blend's own lighting alone")
    args = ap.parse_args(argv_after_ddash())

    look_path = os.path.abspath(args.look)
    with open(look_path) as f:
        look = json.load(f)

    rig_path = args.rig if os.path.exists(args.rig) else os.path.join(
        os.path.dirname(look_path), "rigs", args.rig + ".json")
    with open(rig_path) as f:
        rig = json.load(f)

    scene = bpy.context.scene
    setup_render(scene, look, rig)
    cam = setup_camera(scene, look, rig)
    if not args.no_lights:
        setup_lights(scene, look, cam)
    setup_compositor(scene, rig, os.path.abspath(args.out), args.name)

    print("[pixel_forge] %s at rig '%s': %dx%d px, %dx supersample, ortho %.3f units"
          % (args.name, rig["name"], rig["frame_px"][0], rig["frame_px"][1],
             look["render"]["supersample"], cam.data.ortho_scale))
    bpy.ops.render.render(write_still=False)
    print("[pixel_forge] passes written to %s" % os.path.abspath(args.out))


if __name__ == "__main__":
    main()
