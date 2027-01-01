"""Makes the movement clips: checks them, animates them on a body in Blender, and writes what the game
plays to src/shared/Movement/BodyClips.luau. Run it with

    Blender --background --factory-startup --python-exit-code 1 --python tools/body/build_body.py -- build/body

With --video it also films a chase, with --chaser her walk, grab and throw, and with --quiet her own model
in her walk and sneak, noticing a noise and spotting a Student. Each takes about a minute.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import clips  # noqa: E402
import figure  # noqa: E402

PARTS = list(clips.PARENT)
# Size of each part, and its middle from the joint that holds it.
BOX = {
    "LowerTorso": ((1.83, 0.69, 1.13), (0, 0.358, 0)), "UpperTorso": ((2.01, 2.08, 1.17), (0, 0.71, 0)),
    "Head": ((1.26, 1.25, 1.27), (0, 0.509, 0)),
    "UpperArm": ((1.03, 1.32, 0.83), (0.253, -0.37, 0.08)), "LowerArm": ((0.89, 1.27, 0.99), (0.1, -0.322, 0)),
    "Hand": ((0.82, 0.97, 0.84), (0, -0.255, -0.13)),
    "UpperLeg": ((0.85, 1.9, 0.93), (0, -0.476, 0)), "LowerLeg": ((0.79, 1.38, 0.93), (0, -0.31, 0)),
    "Foot": ((0.79, 0.9, 1.36), (0, -0.067, -0.2)),
}


def kind(part):
    return part if part in BOX else part.replace("Left", "").replace("Right", "")


def corners(pose, part):
    size, middle = BOX[kind(part)]
    side = -1 if part.startswith("Left") else 1
    middle = Vector((middle[0] * side, middle[1], middle[2]))
    for x in (-0.5, 0.5):
        for y in (-0.5, 0.5):
            for z in (-0.5, 0.5):
                yield pose.spot(part, middle + Vector((size[0] * x, size[1] * y, size[2] * z)))


def check_quiet(expect):
    """Her sneak on her own model: the feet, and the skirt round her legs."""
    armature, meshes = figure.model.build()
    her = figure.Figure(armature)
    steps, loop, down = 80, clips.QUIET["loop"], clips.QUIET["down"]
    slip, flat, through, hem = 0, 0, 0, 9
    last = {}
    for i in range(steps):
        her.pose(clips.quiet(i / steps)[0], 1)
        her.show()
        dress, legs, low = figure.cloth(meshes[0])
        through, hem = max(through, figure.pokes(her, dress, legs)), min(hem, low)
        feet = {side: her.world[side + "Foot"].translation.copy() for side in clips.SIDES}
        # The foot that is flat on the floor, after its heel has come down and before it lifts.
        planted = {side for side, late in (("Left", 0), ("Right", 0.5)) if 0.16 < (i / steps + late) % 1 / down < 0.8}
        for side in planted & set(last):
            slip = max(slip, abs(feet[side].y - last[side].y - loop / steps) / (loop / steps))
        # How far the heel is up on whichever planted foot is flatter.
        tips = [abs(clips.foot(clips.QUIET, q)[2]) for q in (i / steps, (i / steps + 0.5) % 1) if q <= down]
        flat = max(flat, min(tips, default=90))
        last = {side: feet[side] for side in planted}
    expect("Quiet feet, on her legs", slip < 0.25, f"slip {slip:.3f} of the distance at most")
    expect("Quiet has a foot down", flat < 5, f"the flatter foot is tipped {flat:.1f} degrees at most")
    expect("Quiet skirt", through < 0.03, f"a leg comes {through:.3f} studs through it at most")
    expect("Quiet hem", hem > 0, f"lowest point {hem:.2f}")
    check_arms(expect, her, meshes[0])


def check_arms(expect, her, body):
    """Her arms on her own model: never in the dress, and each hand on its own side."""
    for name, make, quiet in (("Idle", clips.idle, 0), ("Prowl", clips.prowl, 0), ("Quiet", clips.quiet, 1),
                              ("Spot", clips.spot, 0), ("Notice", clips.notice, 0)):
        gap, own, steps = 9, 9, 24
        for i in range(steps):
            her.pose(make(i / steps)[0], quiet)
            her.show()
            near, side = figure.arm_gap(her, figure.cloth(body)[0])
            gap, own = min(gap, near), min(own, side)
        expect(f"{name} arms, on her model", gap > 0 and own > 0.2,
               f"{gap:.2f} studs from the dress and {own:.2f} from her middle at least")


def check():
    problems = []

    def expect(name, ok, detail):
        print("CHECK" if ok else "PROBLEM", name, detail)
        if not ok:
            problems.append(name)

    for name, (_, frames, length, loops) in clips.CLIPS.items():
        made = clips.sample(name)
        poses = [p for p, _ in made]
        speed = {"Walk": 7, "Jog": 14, "Sprint": 24}.get(name)
        seconds = length / 7 if name == "Quiet" else length / speed if speed else length
        worst, which = 0, ""
        pairs = zip(poses, poses[1:] + (poses[:1] if loops else []))
        for n, (a, b) in enumerate(pairs):
            for part in PARTS:
                angle = math.degrees(a.local()[part].rotation_difference(b.local()[part]).angle)
                angle *= frames / seconds / 60
                if angle > worst:
                    worst, which = angle, f"{part} at frame {n} of {frames}"
        # A strike may be quicker than the eye can follow.
        expect(f"{name} turns", worst <= (45 if name in ("Grab", "Throw") else 25), f"{worst:.1f} degrees in a 60 fps frame at most, {which}")
        lowest, part = min((c.y, part) for p in poses for part in PARTS if "Foot" in part or "Torso" in part for c in corners(p, part))
        # The game takes only the arms from Prowl.
        if name not in ("Jump", "Fall", "Prowl"):
            expect(f"{name} floor", lowest > -0.12, f"lowest point {lowest:.2f}, {part}")
        if speed:
            expect(f"{name} legs reach", max(s for _, s in made) < 0.06, f"short by {max(s for _, s in made):.3f} studs")
            g = {"Walk": clips.WALK, "Jog": clips.JOG, "Sprint": clips.SPRINT}[name]
            slip, steps, last = 0, 400, None
            for i in range(steps):
                p = i / steps
                pose, _ = clips.gait(g, p)
                ball = pose.spot("LeftFoot", Vector((0, -clips.SOLE, -clips.BALL)))
                if p < g["down"]:
                    if last is not None:
                        slip = max(slip, abs(-ball.z + last.z - -g["loop"] / steps) / (g["loop"] / steps))
                    last = ball
            expect(f"{name} feet", slip < 0.1, f"slip {slip:.3f} of the distance at most")
        if name == "Slide":
            top, where = max((c.y, f"{part} at frame {n + 8}") for n, p in enumerate(poses[8:]) for part in PARTS for c in corners(p, part))
            expect("Slide height", top < 3.4, f"highest point {top:.2f}, {where}")
        if name == "StandUp":
            # Both palms reach the floor to push from, and neither goes through it.
            hands = [[min(c.y for c in corners(p, side + "Hand")) for side in clips.SIDES] for p in poses]
            near = sum(all(abs(low) < 0.15 for low in pair) for pair in hands)
            lowest = min(min(pair) for pair in hands)
            expect("StandUp hands", near > 0 and lowest > -0.15, f"both on the floor in {near} frames, lowest {lowest:.2f}")
    check_quiet(expect)
    if problems:
        raise SystemExit("PROBLEMS: " + ", ".join(problems))


def write(path):
    out = [
        "-- Written by tools/body/build_body.py from the movement clips made in Blender. Don't edit it by hand.",
        "-- For each part and frame: its turn in its parent's space as a quaternion, x y z w, in",
        "-- ten-thousandths. hips has how far they move, x y z, in ten-thousandths of a stud, for a body 5.5",
        "-- studs tall. length is in studs for a clip that goes by distance and in seconds for the others.",
        "return {",
    ]
    for name, (_, frames, length, loops) in clips.CLIPS.items():
        made = [p for p, _ in clips.sample(name)]
        out += [f"\t{name} = {{", f"\t\tframes = {frames},", f"\t\tlength = {length:g},", f"\t\tloops = {str(loops).lower()},"]
        out.append('\t\thips = "' + " ".join(str(round(v * 10000)) for p in made for v in p.hips) + '",')
        out.append("\t\tturns = {")
        for part in PARTS:
            last, row = None, []
            for p in made:
                q = p.local()[part]
                if last is not None and last.dot(q) < 0:
                    q = -q
                last = q
                row += [q.x, q.y, q.z, q.w]
            out.append(f'\t\t\t{part} = "' + " ".join(str(round(v * 10000)) for v in row) + '",')
        out += ["\t\t},", "\t},"]
    with open(path, "w") as f:
        f.write("\n".join(out + ["}", ""]))
    print("WROTE", path)


# The body's space to Blender's: Z up, facing -Y.
AXES = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))


def rig():
    """A jointed body. Each part is its own object, as in the game."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    colours = {"Torso": (0.10, 0.17, 0.28), "Arm": (0.10, 0.17, 0.28), "Leg": (0.05, 0.055, 0.07), "Foot": (0.02, 0.02, 0.02)}
    made = {}
    for part in PARTS:
        size, middle = BOX[kind(part)]
        side = -1 if part.startswith("Left") else 1
        bpy.ops.mesh.primitive_cube_add(size=1)
        cube = bpy.context.object
        cube.name = part
        slim = 0.78 if "Arm" in part or "Hand" in part else 0.92
        for v in cube.data.vertices:
            spot = Vector((v.co.x * size[0] * slim, v.co.y * size[1], v.co.z * size[2] * slim))
            v.co = AXES @ (spot + Vector((middle[0] * side, middle[1], middle[2])))
        bevel = cube.modifiers.new("Round", "BEVEL")
        bevel.width, bevel.segments = 0.16, 4
        for face in cube.data.polygons:
            face.use_smooth = True
        paint = bpy.data.materials.new(part)
        paint.use_nodes = True
        tint = next((c for k, c in colours.items() if k in part), (0.62, 0.42, 0.31))
        paint.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*tint, 1)
        paint.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.7
        cube.data.materials.append(paint)
        cube.rotation_mode = "QUATERNION"
        made[part] = cube
    return made


def animate(made, poses, start):
    for f, pose in enumerate(poses):
        for part, cube in made.items():
            q = pose.world[part].to_matrix()
            cube.location = AXES @ pose.joint(part)
            cube.rotation_quaternion = (AXES @ q @ AXES.transposed()).to_quaternion()
            cube.keyframe_insert("location", frame=start + f)
            cube.keyframe_insert("rotation_quaternion", frame=start + f)


def chase_reel(fps):
    """Jog, build up to a sprint, slide, back to the sprint: what a Student does in a chase."""
    poses, reel = [], []
    phase, clock, travelled = 0.0, 0.0, 0.0
    while clock < 5.6:
        slide_t = clock - 3.4
        gain = min(max((clock - 0.9) / 1.5, 0), 1)
        speed = 28 - 4 * slide_t if 0 <= slide_t < 1 else 14 + 10 * gain
        loop = clips.mix(clips.JOG["loop"], clips.SPRINT["loop"], gain)
        phase = (phase + speed / fps / loop) % 1
        travelled += speed / fps
        pose = blend(clips.gait(clips.JOG, phase)[0], clips.gait(clips.SPRINT, phase)[0], clips.ease(gain))
        weight = min(clips.ease(slide_t / 0.12), clips.ease((1.14 - slide_t) / 0.16)) if slide_t > 0 else 0
        if weight > 0:
            pose = blend(pose, clips.slide(min(slide_t, 1))[0], weight)
        poses.append(pose)
        reel.append(travelled)
        clock += 1 / fps
    return poses, reel


def chaser_reel(fps):
    """Walk, a grab that misses, walk on, and a throw."""
    upper = [p for p in PARTS if "Arm" in p or "Hand" in p or p in ("UpperTorso", "Head")]
    poses, reel = [], []
    phase, clock, travelled = 0.0, 0.0, 0.0
    while clock < 6.2:
        speed = 7 * clips.ease((3.9 - clock) / 0.4)
        phase = (phase + speed / fps / clips.WALK["loop"]) % 1
        travelled += speed / fps
        pose = blend(clips.idle(clock / 4 % 1)[0], clips.gait(clips.WALK, phase)[0], clips.ease(speed / 4))
        t = clock - 1.8
        if 0 <= t < 0.9:
            pose = blend(pose, clips.grab(t / 0.9)[0], min(clips.ease(t / 0.05), clips.ease((0.9 - t) / 0.25)), upper)
        # She holds someone in one hand before the throw.
        t = clock - 4.6
        if -0.5 <= t < 0:
            pose = blend(pose, clips.throw(0)[0], clips.ease((t + 0.5) / 0.3), ["RightUpperArm", "RightLowerArm", "RightHand"])
        elif 0 <= t < 1.3:
            start = blend(pose, clips.throw(0)[0], 1, ["RightUpperArm", "RightLowerArm", "RightHand"])
            share = min(clips.ease(t / 0.1), clips.ease((1.3 - t) / 0.25))
            pose = blend(start if t < 0.1 else pose, clips.throw(t / 1.3)[0], share)
        poses.append(pose)
        reel.append(travelled)
        clock += 1 / fps
    return poses, reel


def walk(phase):
    """Her walk at 10 studs a second, as the game mixes it, and how far a loop of it goes."""
    return clips.prowl(phase)[0], clips.CLIPS["Prowl"][2]


def quiet_reel(fps):
    """What each part shows, how long it is, and then each frame: the body, how much of it is the sneak, and
    how far she has come."""
    parts = [("Walk", 2.6, 10, 0, None), ("Quiet walk", 5.2, 7, 1, None), ("Noticing a noise", 2.2, 0, 0, "Notice"),
             ("Spotting a Student", 2.4, 10, 0, "Spot"), ("Spotting a Student from the quiet walk", 2.4, 7, 1, "Spot")]
    upper = [p for p in PARTS if "Arm" in p or "Hand" in p or p in ("UpperTorso", "Head")]
    frames, titles = [], []
    phase, travelled = 0.0, 0.0
    for title, seconds, speed, quiet, act in parts:
        titles.append((title, len(frames) + 1))
        for f in range(round(seconds * fps)):
            pose, loop = walk(phase)
            if quiet:
                pose, loop = clips.quiet(phase)[0], clips.QUIET["loop"]
            if speed == 0:
                pose = clips.idle(f / fps / 4 % 1)[0]
            phase = (phase + speed / fps / loop) % 1
            travelled += speed / fps
            if act:
                make, _, length, _ = clips.CLIPS[act]
                t = f / fps - 0.7
                if 0 <= t < length:
                    share = min(clips.ease(t / 0.05), clips.ease((length - t) / 0.25))
                    pose = blend(pose, make(t / length)[0], share, upper)
            frames.append((pose, quiet, travelled))
    return frames, titles


def film_quiet(folder):
    """Her own model, from the front and low, as a Student sees her, and from her side."""
    fps = 30
    armature, meshes = figure.model.build()
    her = figure.Figure(armature)
    frames, titles = quiet_reel(fps)
    for f, (pose, quiet, _) in enumerate(frames):
        her.pose(pose, quiet)
        her.show(f + 1)
    scene = bpy.context.scene
    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    camera.data.lens = 26
    words = []
    for title, start in titles:
        text = bpy.data.objects.new(title, bpy.data.curves.new(title, "FONT"))
        text.data.body, text.data.size = title, 0.045
        paint = bpy.data.materials.new("Words")
        paint.use_nodes = True
        shader = paint.node_tree.nodes["Principled BSDF"]
        shader.inputs["Emission Color"].default_value = (1, 1, 1, 1)
        shader.inputs["Emission Strength"].default_value = 1
        text.data.materials.append(paint)
        text.parent, text.location = camera, (-0.62, -0.34, -1)
        scene.collection.objects.link(text)
        words.append((text, start))
    for n, (text, start) in enumerate(words):
        end = words[n + 1][1] if n + 1 < len(words) else len(frames) + 1
        for at, hidden in ((0, True), (start, False), (end, True)):
            text.hide_render = hidden
            text.keyframe_insert("hide_render", frame=at)
        # Half of each part from her side, and half from ahead of her. An act is seen from ahead.
        side = start if n < 2 else None
        for at, spot in ((side, (-11.5, -3, 3)), (start if side is None else (start + end) // 2, (-5, -10, 1.8))):
            if at is None:
                continue
            camera.location = spot
            camera.rotation_euler = (Vector((0, 0, 3.7)) - Vector(spot)).to_track_quat("-Z", "Y").to_euler()
            camera.keyframe_insert("location", frame=at)
            camera.keyframe_insert("rotation_euler", frame=at)
    set_scene(scene, fps, [t for _, _, t in frames], [camera], os.path.join(folder, "quiet"))
    bpy.ops.render.render(animation=True)


def set_scene(scene, fps, reel, cuts, folder):
    """The floor that passes under her, the light and the picture. cuts are objects that jump between keys."""
    floor_paint = bpy.data.materials.new("Floor")
    floor_paint.use_nodes = True
    nodes, links = floor_paint.node_tree.nodes, floor_paint.node_tree.links
    checker, where = nodes.new("ShaderNodeTexChecker"), nodes.new("ShaderNodeTexCoord")
    checker.inputs["Scale"].default_value = 0.5
    checker.inputs["Color1"].default_value = (0.19, 0.18, 0.165, 1)
    checker.inputs["Color2"].default_value = (0.13, 0.125, 0.12, 1)
    links.new(where.outputs["Object"], checker.inputs["Vector"])
    links.new(checker.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    bpy.ops.mesh.primitive_plane_add(size=400)
    ground = bpy.context.object
    ground.data.materials.append(floor_paint)
    for f, d in enumerate(reel):
        # The body stays and the floor passes under it.
        ground.location.y = d % 4
        ground.keyframe_insert("location", frame=f + 1)
    for moved in [ground, *cuts]:
        for curve in moved.animation_data.action.layers[0].strips[0].channelbags[0].fcurves:
            for key in curve.keyframe_points:
                key.interpolation = "CONSTANT"
    for at, power, size, tint in (((-6, -6, 9), 900, 5, (1, 0.9, 0.75)), ((7, 5, 6), 500, 4, (0.55, 0.7, 1))):
        lamp = bpy.data.objects.new("Lamp", bpy.data.lights.new("Lamp", "AREA"))
        lamp.data.energy, lamp.data.size, lamp.data.color = power, size, tint
        lamp.location = at
        lamp.rotation_euler = (Vector((0, 0, 2)) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lamp)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.055, 0.065, 1)
    scene.world = world
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 16
    scene.render.fps = fps
    scene.frame_start, scene.frame_end = 1, len(reel)
    scene.render.resolution_x, scene.render.resolution_y = 960, 540
    scene.render.filepath = os.path.join(folder, "f")


def film(folder, make_reel):
    fps = 30
    made = rig()
    scene = bpy.context.scene
    poses, reel = make_reel(fps)
    animate(made, poses, 1)
    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    camera.data.lens = 34
    camera.location = (-11.5, -4.2, 3.4)
    look = Vector((0, 0, 2.3)) - camera.location
    camera.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
    set_scene(scene, fps, reel, [], os.path.join(folder, "frames"))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(folder, "body.blend"), compress=True)
    bpy.ops.render.render(animation=True)


def blend(a, b, t, only=None):
    """Between two poses, or with `only`, a with some of its parts turned towards b."""
    out = clips.Pose()
    out.hips = a.hips.copy() if only else a.hips.lerp(b.hips, t)
    la, lb = a.local(), b.local()
    for part, parent in clips.PARENT.items():
        turn = la[part].slerp(lb[part], t) if not only or part in only else la[part]
        out.set(part, (out.world[parent] @ turn) if parent else turn)
    return out


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    folder = os.path.abspath(args[0])
    os.makedirs(folder, exist_ok=True)
    check()
    write(os.path.join(os.path.dirname(__file__), "..", "..", "src", "shared", "Movement", "BodyClips.luau"))
    if "--video" in args:
        film(folder, chase_reel)
    if "--chaser" in args:
        film(folder, chaser_reel)
    if "--quiet" in args:
        film_quiet(folder)
