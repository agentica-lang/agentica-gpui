"""The animation of the player: ribbons of light that flow round a centre, in a loop.

    blender -b --factory-startup -P ribbons.py -- FOLDER [FIRST LAST [SIZE SAMPLES]]

The README has the command that turns the frames into ribbons.webp; still.png is the first one.
Every movement is a function of `t`, the part of the loop that is done, in whole turns,
so that the frame after the last one is the first one.
"""

import sys

import bpy
import numpy as np
from mathutils import Vector

FRAMES = 96
ALONG, ACROSS = 720, 56
SPARKS = 100
TURN = 2 * np.pi
# Blue, violet, pink, orange, green, teal: linear light, and round again.
PALETTE = np.array(
    [[0.02, 0.12, 1.0], [0.28, 0.03, 1.0], [0.85, 0.03, 0.6], [1.0, 0.26, 0.02], [0.1, 0.85, 0.18], [0.0, 0.6, 0.8]]
)


def wave(turns):
    return np.sin(TURN * turns)


def palette(turns):
    place = np.asarray(turns) % 1 * len(PALETTE)
    index = place.astype(int)
    part = (place - index)[..., None]
    part = part * part * (3 - 2 * part)
    return PALETTE[index % len(PALETTE)] * (1 - part) + PALETTE[(index + 1) % len(PALETTE)] * part


def light(strength, edges):
    """A material that adds its light to what is behind; with `edges`, more where the surface turns away."""
    material = bpy.data.materials.new("light")
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()
    tint = tree.nodes.new("ShaderNodeAttribute")
    tint.attribute_name = "tint"
    emission = tree.nodes.new("ShaderNodeEmission")
    emission.inputs["Strength"].default_value = strength
    tree.links.new(tint.outputs["Color"], emission.inputs["Color"])
    if edges:
        facing = tree.nodes.new("ShaderNodeLayerWeight")
        power = tree.nodes.new("ShaderNodeMath")
        power.operation = "POWER"
        power.inputs[1].default_value = 2.2
        scale = tree.nodes.new("ShaderNodeMath")
        scale.operation = "MULTIPLY_ADD"
        scale.inputs[1].default_value = strength
        scale.inputs[2].default_value = strength * 0.06
        tree.links.new(facing.outputs["Facing"], power.inputs[0])
        tree.links.new(power.outputs[0], scale.inputs[0])
        tree.links.new(scale.outputs[0], emission.inputs["Strength"])
    clear = tree.nodes.new("ShaderNodeBsdfTransparent")
    both = tree.nodes.new("ShaderNodeAddShader")
    output = tree.nodes.new("ShaderNodeOutputMaterial")
    tree.links.new(emission.outputs[0], both.inputs[0])
    tree.links.new(clear.outputs[0], both.inputs[1])
    tree.links.new(both.outputs[0], output.inputs["Surface"])
    return material


def add_mesh(points, faces, material):
    mesh = bpy.data.meshes.new("mesh")
    mesh.from_pydata(np.zeros((points, 3)), [], faces.tolist())
    mesh.polygons.foreach_set("use_smooth", [True] * len(faces))
    mesh.attributes.new("tint", "FLOAT_COLOR", "POINT")
    mesh.materials.append(material)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("mesh", mesh))
    return mesh


def set_mesh(mesh, points, tint):
    alpha = np.ones(tint.shape[:-1] + (1,))
    mesh.vertices.foreach_set("co", points.astype(np.float32).ravel())
    mesh.attributes["tint"].data.foreach_set("color", np.concatenate([tint, alpha], -1).astype(np.float32).ravel())
    mesh.update()


def ribbon():
    i, j = np.meshgrid(np.arange(ALONG), np.arange(ACROSS - 1), indexing="ij")
    after = (i + 1) % ALONG
    faces = np.stack([i * ACROSS + j, after * ACROSS + j, after * ACROSS + j + 1, i * ACROSS + j + 1], -1)
    return add_mesh(ALONG * ACROSS, faces.reshape(-1, 4), light(3.4, edges=True))


def move_ribbon(mesh, t, radius, width, shift, twists, way):
    a = np.linspace(0, 1, ALONG, endpoint=False)[:, None]
    v = np.linspace(-1, 1, ACROSS)[None]
    centre = radius * (1 + 0.15 * wave(3 * a - t + shift) + 0.05 * wave(5 * a + t + 2 * shift))
    lift = radius * (0.2 * wave(2 * a - t + shift) + 0.07 * wave(3 * a + t + 3 * shift))
    half = width * (1 + 0.35 * wave(2 * a + t + shift))
    twist = twists * a + way * t + shift
    r = centre + half * v * wave(twist + 0.25)
    points = np.stack([r * wave(a + 0.25), r * wave(a), lift + half * v * wave(twist)], -1)
    threads = 0.3 + 0.7 * (0.5 + 0.5 * np.cos(9 * np.pi * v)) ** 3
    glow = threads * (1 - v**4) * (0.55 + 0.45 * wave(3 * a - 2 * t + shift))
    set_mesh(mesh, points, palette(0.9 * shift + a + 0.12 * v - t) * glow[..., None])


def sparks():
    corners = np.array([[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]])
    faces = corners[None] + 6 * np.arange(3 * SPARKS)[:, None, None]
    return add_mesh(18 * SPARKS, faces.reshape(-1, 3), light(3, edges=False))


def move_sparks(mesh, t):
    """Three equal groups, a third of a turn apart: a loop takes each to the place of the next."""
    rng = np.random.default_rng(4)
    angle, away, size, hue = rng.random((4, SPARKS))
    height = rng.normal(size=SPARKS)
    corners = np.array([[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]])
    points, tints = [], []
    for group in range(3):
        a = angle + (group + t) / 3
        r = 0.25 + 2.3 * away
        centre = np.stack([r * wave(a + 0.25), r * wave(a), 0.3 * height + 0.15 * wave(hue + t)], -1)
        points.append(centre[:, None] + corners[None] * (0.005 + 0.014 * size**3)[:, None, None])
        glow = 0.25 + 0.75 * (0.5 + 0.5 * wave(t + 7 * hue))
        tints.append(np.repeat((palette(hue) * glow[:, None])[:, None], 6, 1))
    set_mesh(mesh, np.concatenate(points), np.concatenate(tints))


def stage(size, samples):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 1
    scene.cycles.transparent_max_bounces = 48
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 3
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.use_stamp = False
    scene.view_settings.view_transform = "Khronos PBR Neutral"

    scene.world = bpy.data.worlds.new("night")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.0012, 0.0012, 0.004, 1)

    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.location = (0, -4.9, 5.65)
    camera.rotation_euler = (Vector((0, 0, -0.05)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.lens = 47
    scene.collection.objects.link(camera)
    scene.camera = camera

    scene.use_nodes = True
    tree = scene.node_tree
    tree.nodes.clear()
    layers = tree.nodes.new("CompositorNodeRLayers")
    bloom = tree.nodes.new("CompositorNodeGlare")
    bloom.glare_type = "BLOOM"
    bloom.quality = "HIGH"
    bloom.threshold = 0.5
    bloom.size = 6
    output = tree.nodes.new("CompositorNodeComposite")
    tree.links.new(layers.outputs["Image"], bloom.inputs["Image"])
    tree.links.new(bloom.outputs["Image"], output.inputs["Image"])


def main():
    folder, *numbers = sys.argv[sys.argv.index("--") + 1 :]
    first, last, size, samples = [int(n) for n in numbers] + [0, FRAMES - 1, 480, 48][len(numbers) :]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    stage(size, samples)
    # Radius, width, shift, twists and the way of each ribbon.
    shapes = [(1.55 + 0.1 * n, 0.52, n / 4, 1 + n % 2, 1 - 2 * (n % 2)) for n in range(4)]
    shapes += [(0.72, 0.26, 0.4, 2, 1), (0.8, 0.22, 0.9, 1, -1)]
    ribbons = [ribbon() for _ in shapes]
    dust = sparks()
    for frame in range(first, last + 1):
        t = frame / FRAMES
        for mesh, shape in zip(ribbons, shapes):
            move_ribbon(mesh, t, *shape)
        move_sparks(dust, t)
        bpy.context.scene.render.filepath = f"{folder}/{frame:03d}.png"
        bpy.ops.render.render(write_still=True)


main()
