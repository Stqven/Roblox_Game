"""The Chaser's own model, moved by a clip in the way the game does it, to check and to film the clips that
are made for her. It repeats what src/client/PrincipalFigure.luau and ChaserLook.luau do with a body that
walks: change them together.
"""

import math
import os
import sys

from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "chaser"))
import clips  # noqa: E402
import model  # noqa: E402

# The body's space to Blender's: Z up, facing -Y.
AXES = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))
DOWN = Vector((0, 0, -1))
ANKLE, SINK, QUIET_SINK = 0.35, 0.6, 1.0
LEG_ROOM, LEG_WIDE, LEG_FADE = 0.42, 0.55, 0.7
ROUND, HANG, MOST = 0.7, 0.07, 1.75
ARM_OUT = 0.1
# Her dress is widest beside her elbows, so an upper arm that hangs keeps this far out for each stud down.
ARM_CLEAR = 0.52
HANGING = 0.5
# The middle of each arm part from its joint. The game reads her arms from these points.
MIDDLE = {"UpperArm": (0.253, -0.37, 0.08), "LowerArm": (0.1, -0.322, 0), "Hand": (0, -0.255, -0.13)}
LIMBS = ("UpperArm", "LowerArm", "UpperLeg", "LowerLeg")


def directions(pose, quiet):
    """The way each limb points, in Blender's space, as ChaserLook reads it."""
    out = {}

    def middle(side, limb):
        x, y, z = MIDDLE[limb]
        return pose.spot(side + limb, Vector((x * clips.SIDES[side], y, z)))

    for side, s in clips.SIDES.items():
        upper = (middle(side, "LowerArm") - middle(side, "UpperArm")).normalized() + Vector((ARM_OUT * s, 0, 0))
        down = -upper.normalized().y
        short = max(down * ARM_CLEAR - upper.normalized().x * s, 0)
        upper = upper.normalized() + Vector((s * short * min(max(down / HANGING, 0), 1), 0, 0))
        fore = (middle(side, "Hand") - middle(side, "LowerArm")).normalized() + Vector((ARM_OUT * s / 2, 0, 0))
        legs = [pose.world[side + limb] @ Vector((0, -1, 0)) for limb in ("UpperLeg", "LowerLeg")]
        if quiet < 1:
            size = {"UpperLeg": (0, -0.476, 0), "LowerLeg": (0, -0.31, 0), "Foot": (0, -0.067, -0.2)}
            at = [pose.spot(side + limb, Vector(size[limb])) for limb in size]
            legs = [(b - a).normalized().lerp(leg, quiet) for a, b, leg in zip(at, at[1:], legs)]
        for limb, way in zip(LIMBS, (upper, fore, *legs)):
            out[side + limb] = (AXES @ way).normalized()
    return out


class Figure:
    def __init__(self, armature):
        self.armature = armature
        self.rest = {b.name: b.matrix_local.copy() for b in armature.data.bones}
        self.up = {b.name: b.parent.name if b.parent else None for b in armature.data.bones}
        self.world = {}

    def base(self, name):
        """Where a bone is with no turn of its own, once those above it are placed."""
        up = self.up[name]
        return self.world[up] @ self.rest[up].inverted() @ self.rest[name] if up else self.rest[name].copy()

    def turned(self, name, rotation):
        """Places a bone with a turn, in Blender's space, from its rest."""
        at = self.base(name)
        self.world[name] = Matrix.Translation(at.translation) @ (rotation.to_matrix() @ self.rest[name].to_3x3()).to_4x4()

    def aim(self, name, direction, share=1.0):
        at = self.base(name)
        now = at.to_3x3().col[1].normalized()
        axis = now.cross(direction)
        turn = Quaternion(axis.normalized(), now.angle(direction) * share) if axis.length > 1e-4 else Quaternion()
        self.world[name] = Matrix.Translation(at.translation) @ (turn.to_matrix() @ at.to_3x3()).to_4x4()

    def pose(self, body, quiet):
        """Poses her as PrincipalFigure.pose does. quiet, from 0 to 1, is how much of the sneak is in it."""
        ways = directions(body, quiet)

        def spin(part):
            return (AXES @ body.world[part].to_matrix() @ AXES.transposed()).to_quaternion()

        def place(settle):
            self.world = {"Root": Matrix.Translation((0, 0, settle)) @ self.rest["Root"]}
            for name in self.up:
                if name == "UpperTorso":
                    self.turned(name, spin("UpperTorso"))
                elif name == "Head":
                    self.turned(name, spin("Head"))
                elif name in ways:
                    self.aim(name, ways[name])
                elif name != "Root":
                    self.world[name] = self.base(name)

        place(0)
        lowest = min(self.world[side + "Foot"].translation.z for side in clips.SIDES)
        most = SINK + (QUIET_SINK - SINK) * quiet
        settle = min(max(ANKLE - lowest, -most), 0.6)
        place(settle)
        for side in clips.SIDES:
            foot = side + "Foot"
            rest = self.rest[foot].to_3x3().col[1].normalized()
            lift = (self.world[foot].translation.z - ANKLE) / 0.6
            self.aim(foot, rest, min(max(1 - lift, 0.3), 1))
            if quiet > 0:
                self.aim(foot, spin(foot) @ rest, quiet)
        for column in range(model.COLUMNS):
            top = self.rest[f"Skirt{column}A"].translation
            out = Vector((top.x, top.y, 0)).normalized()
            across = Vector((-out.y, out.x, 0))
            for half in "AB":
                name = f"Skirt{column}{half}"
                at = self.base(name)
                rest = at.to_3x3().col[1].normalized()
                angle = math.atan2(rest.dot(out), -rest.z)
                wanted, sneak = angle, HANG
                for side in clips.SIDES:
                    knee, ankle = (self.world[side + limb].translation for limb in ("LowerLeg", "Foot"))

                    def fade(spot):
                        aside = max(0, abs(spot.dot(across)) - LEG_WIDE) / LEG_FADE
                        return math.exp(-aside * aside)

                    spot = knee if half == "A" else ankle
                    offset = spot - at.translation
                    needed = math.atan2(offset.dot(out) + LEG_ROOM, max(-offset.z, 0.3))
                    if needed > angle:
                        wanted = max(wanted, angle + (needed - angle) * fade(spot))
                    for spot in (knee,) if half == "A" else (knee.lerp(ankle, 0.5), ankle):
                        offset = spot - at.translation
                        flat = Vector((offset.dot(out), -offset.z))
                        needed = math.atan2(flat.x, flat.y) + math.asin(min(ROUND / max(flat.length, 0.01), 1))
                        sneak = max(sneak, HANG + (min(needed, MOST) - HANG) * fade(spot))
                wanted += (sneak - wanted) * quiet
                self.world[name] = at
                if wanted > angle or quiet > 0:
                    self.aim(name, out * math.sin(wanted) + DOWN * math.cos(wanted))
        return settle

    def show(self, frame=None):
        """Puts the pose on the armature, and keys it at a frame."""
        for name, up in self.up.items():
            bone = self.armature.pose.bones[name]
            here = self.world[up].inverted() @ self.world[name] if up else self.world[name]
            rest = self.rest[up].inverted() @ self.rest[name] if up else self.rest[name]
            at, turn, _ = (rest.inverted() @ here).decompose()
            bone.rotation_mode = "QUATERNION"
            bone.location, bone.rotation_quaternion = at, turn
            if frame is not None:
                bone.keyframe_insert("location", frame=frame)
                bone.keyframe_insert("rotation_quaternion", frame=frame)


def cloth(body):
    """What of her body mesh is in the dress and what in the legs, as last shown: the dress as a surface,
    the points of the legs, and the lowest point of the dress."""
    import bpy

    bpy.context.view_layer.update()
    made = body.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    names = [m.name.split(".")[0] for m in made.materials]
    points = [v.co.copy() for v in made.vertices]
    dress = [tuple(p.vertices) for p in made.polygons if names[p.material_index] == "Dress"]
    legs = {v for p in made.polygons if names[p.material_index] == "Stocking" for v in p.vertices}
    hem = min(points[v].z for face in dress for v in face)
    return BVHTree.FromPolygons(points, dress), [points[v] for v in legs], hem


def pokes(figure, tree, legs):
    """How far a leg comes through the dress at most, in studs. Every point of a leg is looked at from the
    middle of the leg, which starts inside the skirt."""
    worst = 0
    lines = []
    for side in clips.SIDES:
        hip, knee, ankle = (figure.world[side + limb].translation for limb in ("UpperLeg", "LowerLeg", "Foot"))
        lines += [(hip, knee), (knee, ankle)]
        for a, b in ((hip, knee), (knee, ankle)):
            hit = tree.ray_cast(a, (b - a).normalized(), (b - a).length)
            if hit[0]:
                worst = max(worst, (b - hit[0]).length)
    for point in legs:
        def nearest(line):
            a, b = line
            t = min(max((point - a).dot(b - a) / (b - a).length_squared, 0), 1)
            return a + (b - a) * t
        middle = min((nearest(line) for line in lines), key=lambda p: (point - p).length)
        way = point - middle
        if way.length > 0.01:
            hit = tree.ray_cast(middle, way.normalized(), way.length)
            if hit[0]:
                worst = max(worst, (point - hit[0]).length)
    return worst


def arm_gap(figure, tree):
    """How far her arms are from the dress at the nearest, in studs, and how far each hand is on its own
    side of her chest. Below 0, an arm is in the dress or a hand has crossed over."""
    low, chest = (figure.world[name].translation for name in ("LowerTorso", "UpperTorso"))
    top = chest + figure.world["UpperTorso"].to_3x3().col[1].normalized() * 1.45
    across = (figure.world["RightUpperArm"].translation - figure.world["LeftUpperArm"].translation).normalized()
    gap, own = 9, 9
    for side, s in clips.SIDES.items():
        shoulder, elbow, wrist = (figure.world[side + limb].translation for limb in ("UpperArm", "LowerArm", "Hand"))
        tip = wrist + figure.world[side + "Hand"].to_3x3().col[1].normalized() * 0.7
        own = min(own, (wrist - chest).dot(across) * s, (tip - chest).dot(across) * s)
        # Her sleeve rests against her side below the armpit, so the upper arm counts from two thirds down.
        for a, b, thick in ((shoulder.lerp(elbow, 0.67), elbow, 0.2), (elbow, wrist, 0.2), (wrist, tip, 0.12)):
            for k in range(7):
                point = a.lerp(b, k / 6)
                # The middle of her body at that height.
                middle = Vector((0, 0, point.z))
                if point.z > low.z:
                    ends = (low, chest) if point.z < chest.z else (chest, top)
                    share = min((point.z - ends[0].z) / max(ends[1].z - ends[0].z, 0.01), 1)
                    middle.xy = ends[0].lerp(ends[1], share).xy
                way = (point - middle).normalized()
                # From outside, so that the first thing it meets is the outside of the cloth.
                hit = tree.ray_cast(middle + way * 8, -way, 8)
                if hit[0]:
                    gap = min(gap, (point - middle).length - (hit[0] - middle).length - thick)
    return gap, own
