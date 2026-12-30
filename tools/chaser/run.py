"""The principal's chase run, animated from scratch as a 2 s loop.

What makes it wrong: her chest stays upright, or tips back, at full sprint; both feet land on one line
under her; the leg behind folds up high; the arms are thrown out wide with bent elbows and never fall
into step with the legs; and the head lolls back with the mouth open.

Three full strides (left and right) fill the loop. Each is a little different, so it limps.
Every movement repeats a whole number of times in the loop, so the last frame meets the first.
"""

import math

import bpy
from mathutils import Matrix, Quaternion, Vector

import model

FPS, FRAMES, STRIDES = 30, 60, 3
SPEED = 27  # studs a second, GameConfig.Chaser.ChaseSpeed
PERIOD = FRAMES / FPS / STRIDES
JAW_DROP = 0.44  # studs that her jaw comes down, on top of turning, when her mouth is open
JAW_OUT = 0.2  # and forward, clear of her collar
JAW_TURN = math.radians(13)
DUTY = 0.16  # share of a stride that each foot is down
THIGH, SHIN = model.HIP.z - model.KNEE_Z, model.KNEE_Z - model.ANKLE_Z
TAU = 2 * math.pi


def spline(keys, t):
    """A smooth curve through keys of (time, value), for t inside them."""
    for k in range(len(keys) - 1):
        if t <= keys[k + 1][0]:
            break
    (t0, a), (t1, b) = keys[k], keys[k + 1]

    def slope(i):
        lo, hi = max(i - 1, 0), min(i + 1, len(keys) - 1)
        return (keys[hi][1] - keys[lo][1]) / (keys[hi][0] - keys[lo][0])

    h = t1 - t0
    u = (t - t0) / h
    m0, m1 = slope(k), slope(k + 1)
    return a * (2 * u**3 - 3 * u**2 + 1) + m0 * h * (u**3 - 2 * u**2 + u) + b * (3 * u**2 - 2 * u**3) + m1 * h * (u**3 - u**2)


def ankle(cycle, x, wild):
    """Where an ankle is and how far its toes point down, for a share of the stride since it landed."""
    half = SPEED * DUTY * PERIOD / 2
    if cycle < DUTY:
        # On the floor it slides back at exactly her speed, so it doesn't skate.
        t = cycle / DUTY
        heel = 0.32 * model.smooth(0.55, 1, t)
        return Vector((x, half * (2 * t - 1), model.ANKLE_Z + heel)), 0.65 * model.smooth(0.5, 1, t) - 0.2 * model.smooth(0.3, 0, t)
    t = (cycle - DUTY) / (1 - DUTY)
    y = spline([(-0.15, half * 0.4), (0, half), (0.2, 2.35), (0.42, 1.7), (0.65, -0.7), (0.86, -2.25), (1, -half), (1.15, -half * 0.4)], t)
    z = spline([(-0.15, 0.35), (0, 0.67), (0.2, 1.75 + wild), (0.42, 2.25 + wild), (0.65, 1.55), (0.86, 0.8), (1, model.ANKLE_Z), (1.15, 0.35)], t)
    side = x * (1 + 1.6 * math.sin(math.pi * t))  # swings out, then cuts back to the middle
    return Vector((side, y, z)), spline([(0, 0.65), (0.3, 1.0), (0.7, 0.2), (1, -0.2)], t)


def bent(root, goal, a, b, pole):
    """The middle joint of a two-bone limb that reaches from root to goal, bending towards pole."""
    line = goal - root
    dist = min(line.length, (a + b) * 0.998)
    line.normalize()
    goal = root + line * dist
    x = (a * a - b * b + dist * dist) / (2 * dist)
    out = (pole - line * pole.dot(line)).normalized()
    return root + line * x + out * math.sqrt(max(a * a - x * x, 0)), goal


def wave(t, times, shift=0.0):
    return math.sin(TAU * (t * times + shift))


def arm(t, side):
    """Directions of the upper arm, forearm and hand in chest space. +1 is her left. Never in step."""
    if side > 0:  # flung out, elbow high, the forearm whipping round
        lift = -0.12 + 0.34 * wave(t, 2, 0.1) + 0.12 * wave(t, 5)
        fore = 0.5 * wave(t, 2, 0.42) + 0.2 * wave(t, 1)
        elbow = 0.35 + 0.75 * wave(t, 2, 0.93)
        reach = -0.35 + 0.7 * wave(t, 1, 0.3)
    else:  # trails lower and further back, and snaps
        lift = -0.5 + 0.38 * wave(t, 1, 0.62) + 0.17 * wave(t, 4, 0.2)
        fore = 0.2 + 0.3 * wave(t, 1, 0.1) + 0.32 * wave(t, 2, 0.6)
        elbow = 0.1 + 0.7 * wave(t, 1, 0.4) + 0.25 * wave(t, 4, 0.05)
        reach = -0.25 + 0.65 * wave(t, 2, 0.15)
    upper = Vector((side * 1.0, fore, lift)).normalized()
    lower = (upper * 0.75 + Vector((side * 0.1, reach * 0.8, elbow))).normalized()
    hand = (lower + Vector((side * 0.25 * wave(t, 4, 0.3), 0.3 * wave(t, 5, 0.1), -0.35 + 0.4 * wave(t, 4)))).normalized()
    return upper, lower, hand


def turn(x=0.0, y=0.0, z=0.0):
    return Matrix.Rotation(z, 3, "Z") @ Matrix.Rotation(y, 3, "Y") @ Matrix.Rotation(x, 3, "X")


def aim(rest, direction):
    """Turns a bone's resting direction to a new one by the shortest way."""
    return rest.rotation_difference(direction).to_matrix()


def pose(t):
    """Head position and turn from rest of every body bone at t, from 0 to 1 through the loop."""
    stride = t * STRIDES
    cycle = stride % 1
    limp = wave(t, 1, 0.08)
    step = math.cos(TAU * (cycle - DUTY / 2))  # 1 over her left foot, -1 over her right
    out = {}

    hips = Vector((0.13 * step, 0.0, 3.2 - 0.17 * math.cos(2 * TAU * (cycle - DUTY / 2)) + 0.05 * limp - model.HIP.z))
    # Leaning x is back for positive, y tips towards her right for positive, z twists.
    low = turn(math.radians(-4), math.radians(-8 * step), math.radians(20 * math.sin(TAU * (cycle - 0.04))))
    chest = turn(math.radians(-10 - 5 * limp), math.radians(9 * step + 5 * wave(t, 1, 0.3)),
                 math.radians(-13 * math.sin(TAU * (cycle - 0.1)) + 7 * wave(t, 1, 0.55)))
    loll = turn(math.radians(-17 - 6 * wave(t, 2, 0.2)), math.radians(17 * wave(t, 1, 0.8) + 6 * wave(t, 4)),
                math.radians(8 * wave(t, 1, 0.15)))
    pivot = Vector((0, 0, model.HIP.z))

    def in_hips(p):
        return pivot + hips + low @ (Vector(p) - pivot)

    out["Root"] = (Vector((0, 0, 0)), Matrix.Identity(3))
    out["LowerTorso"] = (in_hips((0, 0, 3.7)), low)
    waist = in_hips((0, 0, 4.6))
    out["UpperTorso"] = (waist, chest)

    def in_chest(p):
        return waist + chest @ (Vector(p) - Vector((0, 0, 4.6)))

    out["Head"] = (in_chest((0, 0, 6.12)), loll)
    gape = 1 + 0.12 * wave(t, 3, 0.1) + 0.08 * wave(t, 5)
    out["Jaw"] = (out["Head"][0] + loll @ Vector((0, 0.1 - JAW_OUT * gape, 0.66 - JAW_DROP * gape)), loll @ turn(JAW_TURN * gape))

    legs = {}
    for side, x in (("Left", 1), ("Right", -1)):
        s = Vector((model.SHOULDER.x * x, model.SHOULDER.y, model.SHOULDER.z))
        rest = (model.spread(s - Vector((0, 0, 1)), x) - s).normalized()
        upper, lower, hand = arm(t, x)
        shoulder = in_chest(s)
        elbow = shoulder + chest @ upper * model.ARM
        wrist = elbow + chest @ lower * model.ARM
        out[f"{side}UpperArm"] = (shoulder, chest @ aim(rest, upper))
        out[f"{side}LowerArm"] = (elbow, chest @ aim(rest, lower))
        out[f"{side}Hand"] = (wrist, chest @ aim(rest, hand))

        hip = in_hips((model.HIP.x * x, 0, model.HIP.z))
        foot, toe = ankle((cycle + (0 if x > 0 else 0.5)) % 1, 0.14 * x, 0.25 * limp * x)
        knee, foot = bent(hip, foot, THIGH, SHIN, Vector((0.25 * x, -1, 0.1)))
        down = Vector((0, 0, -1))
        out[f"{side}UpperLeg"] = (hip, aim(down, (knee - hip).normalized()))
        out[f"{side}LowerLeg"] = (knee, aim(down, (foot - knee).normalized()))
        out[f"{side}Foot"] = (foot, turn(toe))
        legs[side] = (hip, knee, foot)
    return out, legs


def swing_out(point, base, d):
    """How far out from straight down a point is, seen along the direction d of a skirt column."""
    v = point - base
    return math.atan2(v.dot(d), max(-v.z, 0.05))


def skirt(t):
    """The angles each skirt column needs so that the legs stay inside, before smoothing."""
    out, legs = pose(t)
    at, low = out["LowerTorso"]
    angles = []
    for i in range(model.COLUMNS):
        a = model.skirt_angle(i)
        d = low @ Vector((math.sin(a), -math.cos(a), 0))
        d = Vector((d.x, d.y, 0)).normalized()
        flap = 0.09 * wave(t, 6, i / model.COLUMNS) + 0.05 * wave(t, 5, 0.3 * i)
        back = d.y  # 1 behind her, where the air drags the hem out
        first, second = 0.04 + 0.16 * back + flap * 0.4, 0.0 + 0.5 * back + flap
        for hip, knee, foot in legs.values():
            across = Vector((d.y, -d.x, 0))

            def near(p, wide=0.95):
                return math.exp(-(((p - out["LowerTorso"][0]).dot(across) - 0) / wide) ** 2)

            thigh = swing_out(knee, hip, d) + 0.36
            shin = (swing_out(foot, knee, d) + 0.12) * 0.8
            first = max(first, thigh * near(knee))
            second = max(second, shin * near(foot))
        angles.append((min(first, 1.5), min(second, 1.75)))
    return angles


def blur(values, reach):
    """Smooths a looping list."""
    n = len(values)
    w = [math.exp(-((k / reach) ** 2)) for k in range(-6, 7)]
    return [sum(values[(i + k - 6) % n] * w[k] for k in range(13)) / sum(w) for i in range(n)]


def stream(now, t):
    """Adds the hair: dragged out behind her by the air, each lock whipping a little after the last."""
    at, loll = now["Head"]
    for i, a in enumerate(model.LOCKS):
        points = [model.lock_point(i, z) for z in model.LOCK_JOINTS]
        head = at + loll @ (points[0] - Vector((0, 0, 6.12)))
        out = loll @ Vector((math.sin(a), 0, 0))
        for k, name in enumerate("ABC"):
            late = -0.09 * k + i * 0.37
            whip = 0.1 + 0.13 * k
            want = Vector((
                out.x * (0.42 - 0.12 * k) + whip * wave(t, 5, late),
                0.75 + 0.35 * k + whip * wave(t, 3, late + 0.2),
                -0.85 + 0.3 * k + 1.2 * whip * wave(t, 6, late),
            )).normalized()
            rest = points[k + 1] - points[k]
            turned = aim((loll @ rest).normalized(), want) @ loll
            now[f"Hair{i}{name}"] = (head, turned)
            head = head + turned @ rest


def frames():
    """Every bone's head position and turn from rest, for each frame of the loop."""
    raw = [skirt(f / FRAMES) for f in range(FRAMES)]
    for i in range(model.COLUMNS):
        for j in (0, 1):
            line = [raw[f][i][j] for f in range(FRAMES)]
            wide = [max(line[(f + k) % FRAMES] for k in (-1, 0, 1)) for f in range(FRAMES)]
            for f, v in enumerate(blur(wide, 1.3)):
                pair = list(raw[f][i])
                pair[j] = v
                raw[f][i] = tuple(pair)
    out = []
    for f in range(FRAMES):
        now, _ = pose(f / FRAMES)
        at, low = now["LowerTorso"]
        for i in range(model.COLUMNS):
            a = model.skirt_angle(i)
            d = low @ Vector((math.sin(a), -math.cos(a), 0))
            d = Vector((d.x, d.y, 0)).normalized()
            top, knee, hem = (model.skirt_point(i, z) for z in (model.SKIRT_TOP, model.SKIRT_KNEE, model.SKIRT_HEM))
            head = at + low @ (top - Vector((0, 0, 3.7)))
            for name, angle, a0, a1 in ((f"Skirt{i}A", raw[f][i][0], top, knee), (f"Skirt{i}B", raw[f][i][1], knee, hem)):
                want = d * math.sin(angle) - Vector((0, 0, 1)) * math.cos(angle)
                spin = Matrix.Rotation(math.atan2(low[1][0], low[0][0]), 3, "Z")
                turned = aim(spin @ (a1 - a0).normalized(), want) @ spin
                now[name] = (head, turned)
                head = head + turned @ (a1 - a0)
        stream(now, f / FRAMES)
        out.append(now)
    return out


def spot(armature):
    """Keys the moment she spots a Student: shut, then open and far too long in 0.3 s, and shut again."""
    action = bpy.data.actions.new("MouthOpen")
    action.use_fake_user = True
    armature.animation_data_create().action = action
    bone = armature.pose.bones["Jaw"]
    bone.rotation_mode = "QUATERNION"
    rest = armature.data.bones["Jaw"].matrix_local.to_3x3()
    for frame, amount in ((0, 0), (12, 0), (15, 0.35), (21, 1.12), (25, 1), (58, 1.03), (76, 0), (90, 0)):
        # The jaw first drops straight down, then swings.
        bone.location = rest.inverted() @ Vector((0, -JAW_OUT * amount, -JAW_DROP * amount))
        bone.rotation_quaternion = (rest.inverted() @ turn(JAW_TURN * amount) @ rest).to_quaternion()
        bone.keyframe_insert("location", frame=frame)
        bone.keyframe_insert("rotation_quaternion", frame=frame)
    return action


def animate(armature):
    """Keys the run on the armature and returns the poses it used."""
    scene = bpy.context.scene
    scene.render.fps, scene.frame_start, scene.frame_end = FPS, 0, FRAMES
    action = bpy.data.actions.new("ChaseRun")
    armature.animation_data_create().action = action
    rest = {b.name: b.matrix_local.copy() for b in armature.data.bones}
    parent = {b.name: b.parent.name if b.parent else None for b in armature.data.bones}
    poses = frames()
    last = {}
    for f in range(FRAMES + 1):
        now = poses[f % FRAMES]
        world = {n: Matrix.Translation(p) @ (r.to_4x4() @ rest[n].to_3x3().to_4x4()) for n, (p, r) in now.items()}
        for name, matrix in world.items():
            up = parent[name]
            base = rest[up].inverted() @ rest[name] if up else rest[name]
            local = base.inverted() @ (world[up].inverted() @ matrix if up else matrix)
            bone = armature.pose.bones[name]
            bone.rotation_mode = "QUATERNION"
            spot, quat, _ = local.decompose()
            if name in last and last[name].dot(quat) < 0:
                quat = -quat
            last[name] = quat
            bone.location, bone.rotation_quaternion = spot, quat
            bone.keyframe_insert("rotation_quaternion", frame=f)
            if name in ("LowerTorso", "Jaw") or spot.length > 0.001:
                bone.keyframe_insert("location", frame=f)
    return poses
