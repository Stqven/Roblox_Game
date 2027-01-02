"""The movement clips of an R15 body, made from scratch. Each clip gives the turn of every body part in
its parent's space, and how far the hips move, at a moment from 0 to 1.

Space: X to the body's right, Y up, -Z ahead, in studs, for a body 5.5 studs tall. Angles are in degrees:
+x tips a part back, or swings a limb ahead; +y turns left; +z leans left.
"""

import math

from mathutils import Euler, Matrix, Quaternion, Vector

# Where each part is joined to its parent, and where its own middle is from there. Measured in the game.
HIP_Y = 2.18
HIP = Vector((0.546, 0, 0))
THIGH, SHIN = 1.047, 0.621
SOLE = 0.517  # from the ankle down to the floor
BALL = 0.7  # from the ankle ahead to where the stiff foot rolls
WAIST = Vector((0, 0.436, 0))
SHOULDER = Vector((1.0, 1.37, 0))
UPPER, FORE = 0.63, 0.81
NECK = Vector((0, 1.747, 0))
PARENT = {
    "LowerTorso": None, "UpperTorso": "LowerTorso", "Head": "UpperTorso",
    "LeftUpperArm": "UpperTorso", "LeftLowerArm": "LeftUpperArm", "LeftHand": "LeftLowerArm",
    "RightUpperArm": "UpperTorso", "RightLowerArm": "RightUpperArm", "RightHand": "RightLowerArm",
    "LeftUpperLeg": "LowerTorso", "LeftLowerLeg": "LeftUpperLeg", "LeftFoot": "LeftLowerLeg",
    "RightUpperLeg": "LowerTorso", "RightLowerLeg": "RightUpperLeg", "RightFoot": "RightLowerLeg",
}
SIDES = {"Left": -1, "Right": 1}
# The Chaser's own legs, from tools/chaser/model.py: her hip and ankle above the floor, how far out her hips
# are, her thigh and shin, and the ball of her foot ahead of the ankle.
HER_HIP, HER_ANKLE, HER_WIDE = 3.6, 0.35, 0.42
HER_THIGH, HER_SHIN, HER_BALL = 1.65, 1.6, 0.5


def turn(x=0.0, y=0.0, z=0.0):
    """Leaned, then tipped, then turned."""
    return Euler((math.radians(x), math.radians(y), math.radians(z)), "ZXY").to_quaternion()


def ease(t):
    t = min(max(t, 0), 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * t


def loop_spline(keys, t):
    """A smooth closed curve through (time, value) keys."""
    n = len(keys)
    for i in range(n):
        t0, v0 = keys[i]
        t1, v1 = keys[(i + 1) % n]
        if i == n - 1:
            t1 += 1
        u = t if t >= keys[0][0] else t + 1
        if t0 <= u <= t1:
            def slope(k):
                a, b = keys[(k - 1) % n], keys[(k + 1) % n]
                gap = (b[0] - a[0]) % 1
                return (b[1] - a[1]) / gap
            h, s = t1 - t0, (u - t0) / (t1 - t0)
            m0, m1 = slope(i) * h, slope((i + 1) % n) * h
            return ((2 * s**3 - 3 * s**2 + 1) * v0 + (s**3 - 2 * s**2 + s) * m0
                    + (3 * s**2 - 2 * s**3) * v1 + (s**3 - s**2) * m1)
    raise ValueError(t)


class Pose:
    def __init__(self):
        self.hips = Vector((0, 0, 0))
        self.world = {"LowerTorso": Quaternion()}
        self.at = {}

    def set(self, part, quaternion):
        self.world[part] = quaternion

    def spot(self, part, offset):
        """A point given in a part's joint space, in the body's space."""
        return self.joint(part) + self.world[part] @ offset

    def joint(self, part):
        if part == "LowerTorso":
            return Vector((0, HIP_Y, 0)) + self.hips
        side = -1 if part.startswith("Left") else 1
        parent, offset = {
            "UpperTorso": ("LowerTorso", WAIST), "Head": ("UpperTorso", NECK),
            "UpperArm": ("UpperTorso", Vector((SHOULDER.x * side, SHOULDER.y, 0))),
            "LowerArm": ("UpperArm", Vector((0, -UPPER, 0))), "Hand": ("LowerArm", Vector((0, -FORE, 0))),
            "UpperLeg": ("LowerTorso", Vector((HIP.x * side, 0, 0))),
            "LowerLeg": ("UpperLeg", Vector((0, -THIGH, 0))), "Foot": ("LowerLeg", Vector((0, -SHIN, 0))),
        }[part.replace("Left", "").replace("Right", "") if part[0] in "LR" and part != "LowerTorso" else part]
        if parent not in ("LowerTorso", "UpperTorso"):
            parent = ("Left" if side < 0 else "Right") + parent
        return self.joint(parent) + self.world[parent] @ offset

    def leg(self, side, ankle, foot_pitch, out=0.0, up=0.0, hip=None, bones=(THIGH, SHIN)):
        """Bends a leg so that its ankle is at a point. The knee points ahead, `out` degrees to its side and `up` degrees above level.
        With another hip and bones, it turns the leg as those would bend."""
        s = SIDES[side]
        hip = hip or self.joint(side + "UpperLeg")
        thigh_length, shin_length = bones
        way = ankle - hip
        # The knee never quite locks: a leg that straightens fully snaps.
        full, soft = thigh_length + shin_length, 0.045 * (thigh_length + shin_length)
        reach = max(way.length, 0.55)
        if reach > full * 0.945:
            reach = full * 0.945 + soft * (1 - math.exp(-(reach - full * 0.945) / soft))
        way = way.normalized()
        bend = math.acos(max(-1, min(1, (thigh_length**2 + reach**2 - shin_length**2) / (2 * thigh_length * reach))))
        out_r, up_r = math.radians(out), math.radians(up)
        pole = Vector((math.sin(out_r) * math.cos(up_r) * s, math.sin(up_r), -math.cos(out_r) * math.cos(up_r)))
        pole = (pole - way * pole.dot(way)).normalized()
        thigh = way * math.cos(bend) + pole * math.sin(bend)
        knee = hip + thigh * thigh_length
        shin = (hip + way * reach - knee).normalized()
        right = way.cross(pole).normalized()
        for part, down in (("UpperLeg", thigh), ("LowerLeg", shin)):
            self.set(side + part, Matrix((right, -down, right.cross(-down))).transposed().to_quaternion())
        self.set(side + "Foot", turn(foot_pitch, -out * 0.5 * s))
        return (hip + way * reach - ankle).length

    def arm(self, side, swing, out, elbow, inward=0.0, wrist=0.0):
        """swing: ahead of straight down. out: to its side. elbow: how far it is bent."""
        s = SIDES[side]
        upper = self.world["UpperTorso"] @ turn(swing, 0, out * s)
        self.set(side + "UpperArm", upper)
        fore = upper @ turn(0, inward * s, 0) @ turn(elbow)
        self.set(side + "LowerArm", fore)
        self.set(side + "Hand", fore @ turn(wrist))

    def local(self):
        return {p: (self.world[q].inverted() if q else Quaternion()) @ self.world[p] for p, q in PARENT.items()}


# A gait's foot, as it goes round: down from 0 to `down`, then through the air.
def foot(gait, p):
    """Ankle ahead of the hip and above the floor, and the foot's tip: + is toes up."""
    down, loop = gait["down"], gait["loop"]
    strike = gait["strike"]
    sole, toe = gait.get("foot", (SOLE, BALL))
    # The shares of its time on the floor when it has come down flat, and when the heel lifts.
    early, late = gait.get("early", 0.25), gait.get("late", 0.42)

    def planted(q):
        ball = strike + toe - q * loop
        lift = gait["heel"] * ease((q / down - late) / (1 - late)) ** 1.3
        tip = gait["toes"] * (1 - ease(q / down / early)) - lift
        a = math.radians(max(-tip, 0))
        # Round the ball once the heel lifts, round the heel as it lands.
        ahead = ball - toe * math.cos(a) + sole * math.sin(a)
        up = sole * math.cos(a) + toe * math.sin(a)
        return ahead, up, tip

    if p <= down:
        return planted(p)
    e = 1e-3
    a, b = planted(down), planted(0)
    speed_a = [0.36 * (x - y) / e for x, y in zip(a, planted(down - e))]
    speed_b = [0.6 * (x - y) / e for x, y in zip(planted(e), b)]
    keys = [(down, a, speed_a)] + [(t, v, None) for t, v in gait["air"]] + [(1, b, speed_b)]
    for i in range(1, len(keys) - 1):
        (t0, v0, _), (t1, v1, _), (t2, v2, _) = keys[i - 1:i + 2]
        keys[i] = (t1, v1, [(y - x) / (t2 - t0) for x, y in zip(v0, v2)])
    for (t0, v0, m0), (t1, v1, m1) in zip(keys, keys[1:]):
        if t0 <= p <= t1:
            h, s = t1 - t0, (p - t0) / (t1 - t0)
            return tuple(
                (2 * s**3 - 3 * s**2 + 1) * v0[k] + (s**3 - 2 * s**2 + s) * h * m0[k]
                + (3 * s**2 - 2 * s**3) * v1[k] + (s**3 - s**2) * h * m1[k] for k in range(3)
            )


WALK = {
    "loop": 4.0, "down": 0.5, "strike": 0.6, "toes": 3, "heel": 24,
    "air": [(0.68, (-0.42, 0.92, -30)), (0.86, (0.52, 0.7, 2))],
    "hips": -0.32, "bounce": 0.045, "lean": 3, "roll": 3, "yaw": 6, "chest": 7, "arm": (2, 20, 26, 8), "out": 8, "narrow": 0.72,
}
JOG = {
    "loop": 8.4, "down": 0.26, "strike": 0.66, "toes": 3.5, "heel": 32,
    "air": [(0.45, (-1.05, 1.28, -62)), (0.66, (-0.12, 1.12, -28)), (0.86, (0.92, 0.82, 4))],
    "hips": -0.33, "bounce": 0.08, "lean": 6, "roll": 3, "yaw": 7, "chest": 11, "arm": (4, 34, 78, 16), "out": 9, "narrow": 0.78,
}
SPRINT = {
    "loop": 12.2, "down": 0.174, "strike": 0.7, "toes": 3.6, "heel": 34,
    "air": [(0.38, (-1.12, 1.14, -54)), (0.57, (-0.3, 1.13, -34)), (0.76, (0.78, 1.12, -8)), (0.88, (0.98, 0.86, -1))],
    "hips": -0.35, "bounce": 0.09, "lean": 14, "roll": 4, "yaw": 11, "chest": 17, "arm": (6, 56, 95, 24), "out": 8, "narrow": 0.6,
}


def gait(g, p):
    pose = Pose()
    # Lowest just after each landing, highest in the air.
    low = g["down"] * 0.55
    pose.hips = Vector((0.05 * math.sin(2 * math.pi * (p - low)) * -1, g["hips"] - g["bounce"] * math.cos(4 * math.pi * (p - low)), 0))
    ahead = math.cos(2 * math.pi * (p - 0.02))  # 1 as the left foot lands ahead
    drop = math.sin(2 * math.pi * (p - low) + math.pi / 2)
    pelvis = turn(-g["lean"] * 0.45, -g["yaw"] * ahead, g["roll"] * drop * -1)
    pose.set("LowerTorso", pelvis)
    # The chest follows a little after the hips, the other way.
    late = math.cos(2 * math.pi * (p - 0.05))
    nod = 1.6 * math.cos(4 * math.pi * (p - low - 0.04))
    pose.set("UpperTorso", turn(-g["lean"] - nod, g["chest"] * late, g["roll"] * 0.4 * drop))
    # Her eyes stay on what is ahead.
    pose.set("Head", turn(-g["lean"] * 0.25 + nod * 0.3, g["chest"] * 0.12 * late, 0))
    slack = 0
    for side, q in (("Left", p), ("Right", (p + 0.5) % 1)):
        z, y, tip = foot(g, q)
        short = pose.leg(side, Vector((HIP.x * SIDES[side] * g["narrow"], y, -z)), tip)
        if q <= g["down"]:
            slack = max(slack, short)
        swing = math.cos(2 * math.pi * (q - 0.54))  # against the leg on its side
        lag = math.cos(2 * math.pi * (q - 0.6))
        rest, wide, elbow, pump = g["arm"]
        pose.arm(side, rest + wide * swing + g["lean"], g["out"] - 3 * swing, elbow + pump * lag, 14 + 10 * swing, 6 * lag)
    return pose, slack


# Her own arms while she walks. They are twice as long as a Student's and hang beside a wide skirt, so they
# swing less, from the shoulder and straight ahead, and nothing turns the forearms in front of her.
HER_ARMS = {"rest": 2, "swing": 17, "out": 15, "elbow": 20, "pump": 7, "twist": -6}


def prowl(p):
    """Her walk at 10 studs a second. The game takes only the arms from it, and the rest from Walk and Jog."""
    share = 3 / 7
    a, b = gait(WALK, p)[0], gait(JOG, p)[0]
    pose = Pose()
    pose.hips = a.hips.lerp(b.hips, share)
    la, lb = a.local(), b.local()
    for part, parent in PARENT.items():
        turned = la[part].slerp(lb[part], share)
        pose.set(part, (pose.world[parent] @ turned) if parent else turned)
    h = HER_ARMS
    for side, q in (("Left", p), ("Right", (p + 0.5) % 1)):
        swing = math.cos(2 * math.pi * (q - 0.54))  # against the leg on its side
        lag = math.cos(2 * math.pi * (q - 0.64))  # the forearm and the hand drag behind
        pose.arm(side, h["rest"] + h["swing"] * swing, h["out"], h["elbow"] + h["pump"] * lag, h["twist"], 8 * lag)
    return pose, 0


# Her sneak, in her own studs. The toes touch first and the heel comes down after them. One foot is
# flat on the floor at any moment, so her hips stay level.
QUIET = {
    "loop": 5.4, "down": 0.62, "strike": 1.7, "toes": -15, "heel": 34, "early": 0.15, "late": 0.85, "foot": (HER_ANKLE, HER_BALL),
    "air": [(0.78, (-0.3, 0.8, -32)), (0.91, (1.3, 0.64, -18))],
    "sink": 0.55, "narrow": 0.5,
}


# Each hand is held up ahead of its own shoulder.
def HER_PAWS(paw):
    return -16 + 6 * paw, 24, 122 - 5 * paw, -20, -34


def quiet(p):
    """Low and folded forward, with long slow steps. The hands are held up in front and hardly move."""
    pose = Pose()
    sway = math.cos(2 * math.pi * (p - 0.06))  # 1 as the left foot takes her weight
    pose.set("UpperTorso", turn(-30 - 1.2 * math.cos(4 * math.pi * (p - 0.1)), 6 * sway, -2.5 * sway))
    # Her eyes stay on what is ahead, and her head tips from side to side.
    pose.set("Head", turn(-2, 1.5 * sway, 5 * math.cos(2 * math.pi * (p - 0.16))))
    slack = 0
    for side, q in (("Left", p), ("Right", (p + 0.5) % 1)):
        ahead, up, tip = foot(QUIET, q)
        s = SIDES[side]
        hip = Vector((HER_WIDE * s, HER_HIP - QUIET["sink"], 0))
        short = pose.leg(side, Vector((HER_WIDE * s * QUIET["narrow"], up, -ahead)), tip, 6, 0, hip, (HER_THIGH, HER_SHIN))
        if q <= QUIET["down"]:
            slack = max(slack, short)
        paw = math.cos(2 * math.pi * (q - 0.56))
        pose.arm(side, *HER_PAWS(paw))
    # This body's legs are shorter than hers. Its lowest foot is put on the floor.
    lowest = min(pose.spot(side + "Foot", Vector((0, -SOLE, z))).y for side in SIDES for z in (-0.88, 0.48))
    pose.hips = Vector((0, -lowest, 0))
    return pose, slack


def slide(t):
    """One second: the hips drop first and the chest follows, then it settles slowly."""
    pose = Pose()
    # How far down each part is by now.
    hips, legs, chest, arms = (ease(t / d) for d in (0.15, 0.24, 0.17, 0.24))
    settle = ease((t - 0.2) / 0.8)
    push = math.exp(-((t - 0.17) / 0.06) ** 2)  # it lands, and gives a little
    pose.hips = Vector((0.0, mix(-0.25, -1.66, hips) - 0.05 * push, 0.12 * hips))
    pose.set("LowerTorso", turn(mix(-6, 26, hips), mix(0, 10, legs), mix(0, 5, hips)))
    pose.set("UpperTorso", turn(mix(-14, 50, chest) + 5 * push - 3 * settle, mix(0, 17, chest), mix(0, 6, chest)))
    pose.set("Head", turn(mix(-4, 21, chest) - 2 * settle, mix(0, 3, chest), 0))
    # The right leg long and ahead, its heel on the floor. The left one folded, its foot by the right knee.
    lead = Vector((0.36, 1.0, -0.9)).lerp(Vector((0.4, 0.72, -1.6 - 0.04 * settle)), legs)
    pose.leg("Right", lead + Vector((0, 0, 0.12 * hips)), mix(8, 50, legs), 4, mix(0, 75, legs))
    fold = Vector((-0.4, 0.7, -0.45)).lerp(Vector((-0.2, 0.8, -0.6)), legs)
    pose.leg("Left", fold, mix(-4, 12, legs), mix(8, 50, legs), mix(0, 20, legs))
    # The left hand trails behind, close to the floor. The right one is out ahead for balance.
    pose.arm("Left", mix(-30, -82, arms) + 3 * settle, mix(10, 30, arms), mix(80, 14, arms), 0, mix(0, -30, arms))
    pose.arm("Right", mix(50, 22, arms) - 6 * settle, mix(10, 34, arms), mix(90, 48, arms) + 6 * push, 24, 8)
    return pose, 0


def jump(t):
    """The first 0.35 s in the air. The left knee drives up."""
    pose = Pose()
    up = ease(t / 0.6)
    pose.hips = Vector((0, mix(-0.3, 0, up), 0))
    pose.set("LowerTorso", turn(-4))
    pose.set("UpperTorso", turn(mix(-16, -5, up), 6))
    pose.set("Head", turn(4))
    pose.leg("Left", Vector((-0.42, mix(0.7, 1.4, up), mix(-0.2, -0.62, up))), mix(-10, -18, up))
    pose.leg("Right", Vector((0.42, mix(0.52, 0.72, up), mix(0.3, 0.62, up))), mix(-20, -50, up))
    pose.arm("Left", mix(-20, 12, up), mix(12, 34, up), mix(40, 58, up), 10)
    pose.arm("Right", mix(-10, 48, up), mix(12, 30, up), mix(50, 72, up), 10)
    return pose, 0


def fall(t):
    pose = Pose()
    sway = math.sin(2 * math.pi * t)
    pose.set("LowerTorso", turn(-3))
    pose.set("UpperTorso", turn(-9, 3 * sway, 0))
    pose.set("Head", turn(-6))
    pose.leg("Left", Vector((-0.5, 0.98, -0.42 + 0.06 * sway)), -14)
    pose.leg("Right", Vector((0.5, 0.86, 0.3 - 0.06 * sway)), -34)
    pose.arm("Left", 18 + 5 * sway, 52 + 5 * sway, 40, 0)
    pose.arm("Right", 26 - 5 * sway, 50 + 5 * sway, 44, 0)
    return pose, 0


def land(t):
    """0.3 s: the knees give, then push back."""
    pose = Pose()
    give = math.sin(math.pi * t**0.75) ** 1.5
    pose.hips = Vector((0, -0.06 - 0.4 * give, 0.12 * give))
    pose.set("LowerTorso", turn(-10 * give))
    pose.set("UpperTorso", turn(-26 * give))
    pose.set("Head", turn(-6 * give))
    for side, s in SIDES.items():
        pose.leg(side, Vector((0.52 * s, SOLE, -0.16 * s * -1 * give)), 0, 8 * give)
        pose.arm(side, 4 - 20 * give, 9 + 24 * give, 14 + 26 * give, 6)
    return pose, 0


def upper(chest, right, left):
    """A standing body with only its chest and arms posed, for a move that goes on top of the steps."""
    pose = Pose()
    pose.set("UpperTorso", turn(chest[0], chest[1]))
    pose.set("Head", turn(chest[0] * 0.2, chest[1] * 0.25))
    for side, s in SIDES.items():
        pose.leg(side, Vector((0.52 * s, SOLE, 0)), 0)
    pose.arm("Right", *right)
    pose.arm("Left", *left)
    return pose, 0


def through(keys, s):
    """Eased from one key to the next. Each key is a time and a list of tuples."""
    for (t0, a), (t1, b) in zip(keys, keys[1:]):
        if s <= t1:
            k = ease((s - t0) / (t1 - t0))
            return [tuple(mix(x, y, k) for x, y in zip(p, q)) for p, q in zip(a, b)]
    return keys[-1][1]


REST = [(-2, 0), (2, 7, 18, 6), (2, 7, 18, 6)]


def grab(t):
    """0.9 s. The right arm is cocked back with the whole chest, and is all the way out after 0.2 s, when
    the grab counts. A miss carries on across the body."""
    return upper(*through([
        (0, REST),
        (0.12, [(6, -30), (-34, 34, 92, 0), (46, 14, 48, 12)]),
        (0.2, [(-15, 20), (84, 6, 8, 0), (-14, 16, 46, 6)]),
        (0.36, [(-17, 30), (72, -8, 14, 14), (-22, 18, 50, 6)]),
        (0.9, REST),
    ], t * 0.9))


def react(keys, s):
    """Like upper, for keys that also turn the head."""
    chest, head, right, left = flow(keys, s)
    pose, slack = upper(chest, right, left)
    pose.set("Head", pose.world["UpperTorso"] @ turn(*head))
    return pose, slack


READY = [(-2, 0), (-0.4, 0, 0), (2, 7, 18, 6), (2, 7, 18, 6)]


def spot(t):
    """0.7 s, as she sees a Student: she jerks upright with her elbows thrown out, then drops her chest and
    head towards them with both arms wide. Only the chest and arms, so her steps go on."""
    return react([
        (0, READY),
        (0.13, [(13, 6), (9, 0, -7), (-18, 56, 84, 0), (-10, 46, 96, 0)]),
        (0.3, [(-24, -5), (19, 0, 8), (24, 52, 46, 8), (14, 60, 58, 8)]),
        (0.46, [(-22, -4), (17, 0, 9), (20, 50, 50, 8), (12, 57, 60, 8)]),
        (0.7, READY),
    ], t * 0.7)


def notice(t):
    """1.2 s, as she hears something: her arms stop, she turns an ear one way, listens, then snaps her
    head the other way. Only the chest and arms."""
    return react([
        (0, READY),
        (0.18, [(4, 12), (4, 30, 13), (-6, 16, 62, 10), (4, 13, 50, 10)]),
        (0.52, [(3, 14), (3, 33, 16), (-6, 16, 64, 10), (4, 13, 52, 10)]),
        (0.7, [(-5, -13), (4, -31, -12), (3, 14, 54, 10), (-6, 17, 64, 10)]),
        (0.92, [(-6, -14), (4, -34, -14), (3, 14, 54, 10), (-6, 17, 64, 10)]),
        (1.2, READY),
    ], t * 1.2)


def flow(keys, s):
    """Like through, but it only slows down where a value turns back, so that one key runs into the next."""
    times = [t for t, _ in keys]
    rows = [[v for group in values for v in group] for _, values in keys]
    n = next((k for k in range(len(keys) - 1) if s <= times[k + 1]), len(keys) - 2)

    def slope(k, c):
        if k in (0, len(keys) - 1):
            return 0
        a = (rows[k][c] - rows[k - 1][c]) / (times[k] - times[k - 1])
        b = (rows[k + 1][c] - rows[k][c]) / (times[k + 1] - times[k])
        return 0 if a * b <= 0 else 2 * a * b / (a + b)

    h = times[n + 1] - times[n]
    u = min(max((s - times[n]) / h, 0), 1)
    flat = [
        (2 * u**3 - 3 * u**2 + 1) * rows[n][c] + (u**3 - 2 * u**2 + u) * h * slope(n, c)
        + (3 * u**2 - 2 * u**3) * rows[n + 1][c] + (u**3 - u**2) * h * slope(n + 1, c) for c in range(len(rows[0]))
    ]
    out = []
    for group in keys[0][1]:
        out.append(tuple(flat[:len(group)]))
        flat = flat[len(group):]
    return out


# Chest, head, pelvis, hips, right arm, left arm, right ankle and foot, left ankle and foot.
THROW = [
    # Someone held out in one hand.
    (0, [(-4, 4), (0, 0), (0, 0), (0, -0.06, 0), (72, -4, 8, 0), (4, 8, 20, 6), (0.52, SOLE, 0, 0), (-0.52, SOLE, 0, 0)]),
    # Drawn back: shoulders side on, weight on the bent back leg, the left arm out ahead, the front foot coming up.
    (0.32, [(15, -58), (2, -8), (6, -34), (0.1, -0.34, 0.36), (8, 98, 14, 0), (18, 82, 12, 0), (0.55, SOLE, 0.62, 0), (-0.46, 0.8, -0.62, 6)]),
    # The front foot plants and the hips go first. The chest and the arm are still behind, bent like a bow.
    (0.45, [(17, -34), (0, -6), (4, 8), (0.02, -0.34, -0.2), (52, 100, 50, 0), (6, 60, 50, 10), (0.55, 0.78, 0.6, -24), (-0.42, SOLE, -1.12, 0)]),
    # Let go, over the braced front leg.
    (0.55, [(-14, 16), (-2, 4), (-6, 20), (-0.04, -0.3, -0.5), (128, 4, 10, 0), (-18, 26, 84, 20), (0.5, 0.96, 0.5, -44), (-0.42, SOLE, -1.12, 0)]),
    # Through: folded over the front leg, the arm across the body, the back leg swinging up behind.
    (0.74, [(-44, 42), (-14, 10), (-20, 26), (-0.08, -0.42, -0.66), (52, -14, 16, 16), (-44, 24, 70, 10), (0.44, 1.1, 0.5, -58), (-0.42, SOLE, -1.12, 0)]),
    (0.95, [(-30, 24), (-8, 5), (-12, 12), (-0.02, -0.36, -0.5), (24, 0, 24, 12), (-16, 16, 46, 8), (0.5, 0.78, -0.1, -8), (-0.44, SOLE, -1.12, 0)]),
    (1.12, [(-13, 8), (-3, 2), (-5, 4), (0, -0.2, -0.24), (8, 5, 22, 8), (-2, 9, 26, 6), (0.52, SOLE, 0, 0), (-0.48, 0.74, -0.55, -8)]),
    (1.3, [(-2, 0), (0, 0), (0, 0), (0, -0.05, 0), (2, 7, 18, 6), (2, 7, 18, 6), (0.52, SOLE, 0, 0), (-0.52, SOLE, 0, 0)]),
]


def throw(t):
    """1.3 s, with the whole body and one arm, as a javelin is thrown. It lets go after 0.55 s."""
    chest, head, pelvis, hips, right, left, right_foot, left_foot = flow(THROW, t * 1.3)
    pose = Pose()
    pose.hips = Vector(hips)
    pose.set("LowerTorso", turn(*pelvis))
    pose.set("UpperTorso", turn(*chest))
    pose.set("Head", turn(*head))
    pose.leg("Right", Vector(right_foot[:3]), right_foot[3], 8 - pelvis[1] * 0.6)
    pose.leg("Left", Vector(left_foot[:3]), left_foot[3], 8 + pelvis[1] * 0.3)
    pose.arm("Right", *right)
    pose.arm("Left", *left)
    return pose, 0


# Chest, head, pelvis, hips, right arm, left arm, right ankle and foot, left ankle and foot.
STAND_UP = [
    # Low, as a slide leaves the body.
    (0, [(8, 8), (2, 0), (14, 6), (0, -1.45, 0.1), (44, 22, 40, 6), (8, 26, 40, 0), (0.45, 0.62, -1.15, 20), (-0.5, 0.6, 0.9, -8)]),
    # Tipped forward, with the palms on the floor ahead to push from.
    (0.2, [(-48, 0), (-6, 0), (-16, 0), (0, -1.3, 0.1), (64, 14, 6, 0), (64, 14, 6, 0), (0.55, SOLE, -0.6, 0), (-0.55, 0.75, 1.2, -15)]),
    # Up off the hands, over the legs.
    (0.55, [(-30, 0), (-6, 0), (-12, 0), (0, -0.55, 0.1), (44, 14, 30, 4), (44, 14, 30, 4), (0.53, SOLE, -0.3, 0), (-0.53, 0.75, 0.55, -18)]),
    (1, [(-2, 0), (0, 0), (0, 0), (0, -0.05, 0), (2, 7, 18, 6), (2, 7, 18, 6), (0.52, SOLE, 0, 0), (-0.52, SOLE, 0, 0)]),
]


def stand_up(t):
    """0.4 s, up from a cancelled slide: the hands go to the floor and push."""
    chest, head, pelvis, hips, right, left, right_foot, left_foot = flow(STAND_UP, t)
    pose = Pose()
    pose.hips = Vector(hips)
    pose.set("LowerTorso", turn(*pelvis))
    pose.set("UpperTorso", turn(*chest))
    pose.set("Head", turn(*head))
    pose.leg("Right", Vector(right_foot[:3]), right_foot[3], 8)
    pose.leg("Left", Vector(left_foot[:3]), left_foot[3], 8)
    pose.arm("Right", *right)
    pose.arm("Left", *left)
    return pose, 0


def idle(t):
    """Four seconds: breathing, with the weight on the right leg."""
    pose = Pose()
    breath = math.sin(2 * math.pi * t)
    late = math.sin(2 * math.pi * (t - 0.08))
    pose.hips = Vector((0.07, -0.045 - 0.01 * breath, 0))
    pose.set("LowerTorso", turn(0, 3, -2))
    pose.set("UpperTorso", turn(-2 + 1.2 * breath, -1, 1.2))
    pose.set("Head", turn(-1 - 0.6 * late, 0, 0))
    pose.leg("Left", Vector((-0.6, SOLE, -0.14)), 0, 14)
    pose.leg("Right", Vector((0.52, SOLE, 0.1)), 0, 6)
    pose.arm("Left", 3 + 1.5 * late, 7 + 1.2 * breath, 16, 8)
    pose.arm("Right", 1 + 1.5 * late, 6 + 1.2 * breath, 20, 8)
    return pose, 0


# name: what makes it, frames, seconds or studs for all of it, whether it goes round
CLIPS = {
    "Idle": (idle, 24, 4.0, True),
    "Walk": (lambda p: gait(WALK, p), 30, WALK["loop"], True),
    "Jog": (lambda p: gait(JOG, p), 30, JOG["loop"], True),
    "Sprint": (lambda p: gait(SPRINT, p), 30, SPRINT["loop"], True),
    "Slide": (slide, 40, 1.0, False),
    "StandUp": (stand_up, 24, 0.4, False),
    "Jump": (jump, 12, 0.35, False),
    "Fall": (fall, 24, 1.6, True),
    "Land": (land, 12, 0.3, False),
    "Grab": (grab, 46, 0.9, False),
    "Throw": (throw, 79, 1.3, False),
    "Prowl": (prowl, 30, mix(WALK["loop"], JOG["loop"], 3 / 7), True),  # only her arms are used
    "Quiet": (quiet, 40, QUIET["loop"], True),  # in studs on her own legs
    "Spot": (spot, 43, 0.7, False),
    "Notice": (notice, 61, 1.2, False),
}


def sample(name):
    """Every frame of a clip. One that doesn't go round has its last moment too."""
    make, frames, _, loops = CLIPS[name]
    return [make(f / frames if loops else f / (frames - 1)) for f in range(frames)]
