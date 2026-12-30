"""Builds the principal and her chase run, and writes the files that Roblox imports.

    Blender --background --factory-startup --python-exit-code 1 --python tools/chaser/build_chaser.py -- <folder>

Writes principal.blend, principal.fbx (skinned meshes, rig and the ChaseRun animation) and one
colour texture for each mesh, and her animations for Roblox (see roblox_animation.py). Checks the
budgets and the run first, and stops if one fails.
"""

import os
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import model  # noqa: E402
import roblox_animation  # noqa: E402
import run  # noqa: E402

MAX_TRIANGLES = 20000  # Roblox's limit for one mesh
SIZE = 1024


def check(armature, meshes, poses):
    for m in meshes:
        count = sum(len(p.vertices) - 2 for p in m.data.polygons)
        most = max(len(v.groups) for v in m.data.vertices)
        assert count <= MAX_TRIANGLES, f"{m.name} has {count} triangles"
        assert most <= 4, f"{m.name} has a point on {most} bones"
        print(f"CHECK {m.name}: {count} triangles, at most {most} bones a point")

    # A planted foot has to slide back at her own speed, and never go through the floor.
    worst, planted = 0, 0
    for side, shift in (("Left", 0), ("Right", 0.5)):
        name = f"{side}Foot"
        for f in range(run.FRAMES):
            cycle = (f / run.FRAMES * run.STRIDES + shift) % 1
            step = run.STRIDES / run.FRAMES
            assert poses[f][name][0].z > model.ANKLE_Z - 0.03, f"{name} is under the floor in frame {f}"
            if cycle + step <= run.DUTY:
                moved = poses[(f + 1) % run.FRAMES][name][0].y - poses[f][name][0].y
                worst = max(worst, abs(moved * run.FPS - run.SPEED))
                planted += 1
    assert planted and worst < 1, f"a planted foot is off by {worst:.2f} studs a second"
    print(f"CHECK planted feet: off by {worst:.2f} studs a second at most, over {planted} frames")

    curves = armature.animation_data.action.layers[0].strips[0].channelbags[0].fcurves
    gap = max(abs(abs(c.evaluate(0)) - abs(c.evaluate(run.FRAMES))) for c in curves)
    assert gap < 1e-4, f"the loop doesn't close: {gap}"
    print(f"CHECK loop closes to within {gap:.6f}")


def bake(meshes, folder):
    """Bakes each mesh's colour, darkened where little light reaches, into one texture."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.render.bake.margin = 6
    for m in meshes:
        bpy.ops.object.select_all(action="DESELECT")
        m.select_set(True)
        bpy.context.view_layer.objects.active = m
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")
        layers = []
        for kind in ("DIFFUSE", "AO"):
            image = bpy.data.images.new(f"{m.name}{kind}", SIZE, SIZE)
            for slot in m.material_slots:
                nodes = slot.material.node_tree.nodes
                node = nodes.new("ShaderNodeTexImage")
                node.image = image
                nodes.active = node
            if kind == "DIFFUSE":
                bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
            else:
                bpy.ops.object.bake(type="AO")
            pixels = np.empty(SIZE * SIZE * 4, np.float32)
            image.pixels.foreach_get(pixels)
            layers.append(pixels.reshape(-1, 4))
        colour, light = layers
        colour[:, :3] *= 0.45 + 0.55 * light[:, :3]
        colour[:, 3] = 1
        final = bpy.data.images.new(m.name, SIZE, SIZE)
        final.pixels.foreach_set(colour.ravel())
        final.filepath_raw = os.path.join(folder, f"{m.name}.png")
        final.file_format = "PNG"
        final.save()

        mat = bpy.data.materials.new(m.name)
        mat.use_nodes = True
        node = mat.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = final
        shader = mat.node_tree.nodes["Principled BSDF"]
        shader.inputs["Roughness"].default_value = 0.8
        mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
        for p in m.data.polygons:
            p.material_index = 0
        m.data.materials.clear()
        m.data.materials.append(mat)


def hide_folder(path, folder):
    """Blanks this computer's folder names in the FBX, because the file is uploaded.

    The names are stored with their length, so the filler has to be exactly as long.
    """
    with open(path, "rb") as f:
        data = f.read()
    name = folder.encode()
    data = data.replace(name, b"/" + b"x" * (len(name) - 1))
    home = os.path.expanduser("~").encode()
    assert home not in data, "the FBX still names this computer's folders"
    with open(path, "wb") as f:
        f.write(data)
    print("CHECK no folder names in the FBX")


def main():
    folder = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    os.makedirs(folder, exist_ok=True)
    armature, meshes = model.build()
    solid = [m for m in meshes if m.name != "PrincipalGlow"]
    run.spot(armature)
    check(armature, meshes, run.animate(armature))
    armature.data.pose_position = "REST"
    bake(solid, folder)
    armature.data.pose_position = "POSE"
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(folder, "principal.blend"), compress=True)
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(folder, "principal.fbx"), object_types={"ARMATURE", "MESH"},
        add_leaf_bones=False, bake_anim=True, bake_anim_use_nla_strips=False,
        bake_anim_use_all_actions=False, bake_anim_simplify_factor=0, path_mode="COPY", embed_textures=True,
        axis_forward="-Z", axis_up="Y", apply_scale_options="FBX_SCALE_ALL",
    )
    hide_folder(os.path.join(folder, "principal.fbx"), folder)
    roblox_animation.save(armature, folder)
    print("WROTE", folder)


main()
