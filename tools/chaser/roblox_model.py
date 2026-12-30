"""Writes the two files that put her in the game: src/client/Principal.model.json, her bones and
meshes, and src/client/ChaseRunFrames.luau, the pose of every bone in each frame of the chase run.

Run it on a finished build. It takes a few seconds:

    Blender --background build/chaser/principal.blend --python-exit-code 1 \\
      --python tools/chaser/roblox_model.py -- src/client

The game poses her bones itself, so it needs no uploaded animation. If her meshes change, upload the
new FBX, insert it in Studio and copy the ids, sizes and offsets into MESHES.
"""

import json
import os
import sys

import bpy

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from roblox_animation import FPS, in_roblox  # noqa: E402

# As Roblox imported model 102448165565371: mesh, texture, size, and middle above the middle of RootPart.
MESHES = {
    "PrincipalBody": (97105842057105, 136595460320121, (4.682926, 6.548959, 2.442207), (0, 3.24786, 0.00588)),
    "PrincipalHead": (112459489402423, 107607325256900, (1.236084, 1.565, 1.544507), (0, 6.8725, -0.23227)),
    "PrincipalHair": (100783552026457, 133675357114928, (2.137949, 3.329344, 1.891301), (-0.0006, 6.08191, -0.02696)),
    "PrincipalGlow": (134795474935969, None, (0.457357, 0.054, 0.02663), (0, 6.975, -0.554)),
}
SEE_THROUGH = {"PrincipalHead", "PrincipalBody"}  # without DoubleSided you see through her open mouth
EYES = [1, 0.376, 0.039]
STILL = {"CanCollide": False, "CanTouch": False, "CanQuery": False, "Massless": True}


def frame(values):
    values = [round(v, 5) + 0 for v in values]
    return {"CFrame": {"position": values[:3], "orientation": [values[3:6], values[6:9], values[9:]]}}


def bone(b):
    rest = b.parent.matrix_local.inverted() @ b.matrix_local if b.parent else b.matrix_local
    at = in_roblox(rest) if b.parent else [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]
    return {
        "Name": b.name,
        "ClassName": "Bone",
        "Properties": {"CFrame": frame(at)},
        "Children": [bone(c) for c in b.children],
    }


def model(armature):
    root = {
        "Name": "RootPart",
        "ClassName": "Part",
        "Id": "root",
        "Properties": {"Size": [2, 2, 1], "Anchored": True, "Transparency": 1, "CastShadow": False, **STILL},
        "Children": [bone(b) for b in armature.data.bones if b.parent is None],
    }
    parts = [root]
    for name, (mesh, texture, size, at) in MESHES.items():
        where = [*at, 1, 0, 0, 0, 1, 0, 0, 0, 1]
        look = {"DoubleSided": name in SEE_THROUGH}
        children = [
            {
                "Name": "Joint",
                "ClassName": "Motor6D",
                "Properties": {"C0": frame(where)},
                "Attributes": {"Rojo_Target_Part0": "root", "Rojo_Target_Part1": name},
            }
        ]
        if texture:
            picture = f"rbxassetid://{texture}"
            look["TextureID"] = picture
            children.append({"Name": "Surface", "ClassName": "SurfaceAppearance", "Properties": {"ColorMap": picture}})
        else:
            look.update({"Material": "Neon", "Color": EYES})
        parts.append({
            "Name": name,
            "ClassName": "MeshPart",
            "Id": name,
            "Properties": {
                "MeshId": f"rbxassetid://{mesh}",
                "Size": size,
                "InitialSize": {"Vector3": size},
                "CFrame": frame(where),
                **look,
                **STILL,
            },
            "Children": children,
        })
    return {"ClassName": "Model", "Attributes": {"Rojo_Target_PrimaryPart": "root"}, "Children": parts}


def run(armature):
    action = bpy.data.actions["ChaseRun"]
    armature.data.pose_position = "POSE"
    armature.animation_data.action = action
    first, last = (round(f) for f in action.frame_range)
    turns = {b.name: [] for b in armature.pose.bones}
    moves = {b.name: [] for b in armature.pose.bones}
    for f in range(first, last):  # the last frame is the first again
        bpy.context.scene.frame_set(f)
        for b in armature.pose.bones:
            at, turn, _ = b.matrix_basis.decompose()
            # in_roblox, as a quaternion: a half turn round Y flips the signs of x and z.
            turns[b.name].append((-turn.x, turn.y, -turn.z, turn.w))
            moves[b.name].append((-at.x, at.y, -at.z))
    out = [
        "-- Written by tools/chaser/roblox_model.py from the chase run made in Blender. Don't edit it by hand.",
        "-- For each bone and frame: its turn from rest as a quaternion, x y z w, in ten-thousandths. moves has",
        "-- the bones that also move, in ten-thousandths of a stud.",
        "return {",
        f"\tframes = {last - first},",
        f"\tseconds = {(last - first) / FPS:g},",
        "\tturns = {",
    ]

    def write(name, rows):
        out.append(f'\t\t{name} = "' + " ".join(str(round(v * 10000)) for row in rows for v in row) + '",')

    for name, rows in turns.items():
        write(name, rows)
    out += ["\t},", "\tmoves = {"]
    for name, rows in moves.items():
        if any(abs(v) > 0.0005 for row in rows for v in row):
            write(name, rows)
    return "\n".join(out + ["\t},", "}", ""])


if __name__ == "__main__":
    folder = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    principal = bpy.data.objects["Principal"]
    with open(os.path.join(folder, "Principal.model.json"), "w") as file:
        json.dump(model(principal), file, indent=1)
        file.write("\n")
    with open(os.path.join(folder, "ChaseRunFrames.luau"), "w") as file:
        file.write(run(principal))
    print("WROTE Principal.model.json and ChaseRunFrames.luau")
