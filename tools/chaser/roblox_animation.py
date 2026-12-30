"""Writes her animations as Roblox KeyframeSequences, because Roblox drops them when it imports the FBX.

It runs as part of build_chaser.py. To run it alone on a finished build, which takes a few seconds:

    Blender --background build/chaser/principal.blend --python-exit-code 1 \\
      --python tools/chaser/roblox_animation.py -- build/chaser

Writes ChaseRun.rbxmx and MouthOpen.rbxmx, and joints.json: where each joint should be in some
frames of the run, measured from her RootPart in Roblox's axes, to check the result in Studio.
"""

import json
import os
import sys

import bpy

FPS = 30
# Action: whether it loops, and the bones it moves (None is all of them).
ACTIONS = {"ChaseRun": (True, None), "MouthOpen": (False, {"Jaw"})}


def in_roblox(matrix):
    """A bone's movement from rest. Roblox's importer turns every bone half a turn round its own length."""
    (x, y, z), turn, _ = matrix.decompose()
    m = turn.to_matrix()
    flip = (-1, 1, -1)
    return [-x, y, -z] + [m[r][c] * flip[r] * flip[c] for r in range(3) for c in range(3)]


def write_pose(out, name, frame, weight, children):
    tags = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
    cframe = "".join(f"<{t}>{v:.6g}</{t}>" for t, v in zip(tags, frame))
    out.append(
        f'<Item class="Pose"><Properties><string name="Name">{name}</string>'
        f'<CoordinateFrame name="CFrame">{cframe}</CoordinateFrame><float name="Weight">{weight}</float></Properties>'
    )
    for child in children:
        child()
    out.append("</Item>")


def save_sequence(armature, action, folder, loop, moves):
    armature.animation_data.action = action
    first, last = (round(f) for f in action.frame_range)
    out = [
        '<roblox version="4"><Item class="KeyframeSequence"><Properties>'
        f'<string name="Name">{action.name}</string><bool name="Loop">{str(loop).lower()}</bool>'
        f'<token name="Priority">{2 if moves is None else 3}</token></Properties>'  # Action, or Action2 above it
    ]

    def bone(b):
        moved = moves is None or b.name in moves
        inside = [c for c in b.children if moves is None or c.name in moves or any(d.name in moves for d in c.children_recursive)]
        frame = in_roblox(b.matrix_basis) if moved else [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]
        write_pose(out, b.name, frame, int(moved), [lambda c=c: bone(c) for c in inside])

    for f in range(first, last + 1):
        bpy.context.scene.frame_set(f)
        out.append(f'<Item class="Keyframe"><Properties><float name="Time">{(f - first) / FPS:.6f}</float></Properties>')
        roots = [b for b in armature.pose.bones if b.parent is None]
        write_pose(out, "RootPart", [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1], 0, [lambda b=b: bone(b) for b in roots])
        out.append("</Item>")
    out.append("</Item></roblox>")
    with open(os.path.join(folder, f"{action.name}.rbxmx"), "w") as file:
        file.write("\n".join(out))
    print(f"WROTE {action.name}: {(last - first) / FPS:.2f} s")


def save(armature, folder):
    armature.data.pose_position = "POSE"
    for name, (loop, moves) in ACTIONS.items():
        for b in armature.pose.bones:
            b.matrix_basis.identity()
        save_sequence(armature, bpy.data.actions[name], folder, loop, moves)
    armature.animation_data.action = bpy.data.actions["ChaseRun"]
    joints = {}
    for f in range(0, 60, 7):
        bpy.context.scene.frame_set(f)
        joints[str(f)] = {b.name: [round(-b.head.x, 4), round(b.head.z, 4), round(b.head.y, 4)] for b in armature.pose.bones}
    with open(os.path.join(folder, "joints.json"), "w") as file:
        json.dump(joints, file)


if __name__ == "__main__":
    save(bpy.data.objects["Principal"], os.path.abspath(sys.argv[sys.argv.index("--") + 1]))
