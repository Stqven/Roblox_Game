"""Builds the principal, the game's Chaser, in Blender: one skinned figure and her armature.

One Blender unit is one stud. She faces -Y, up is +Z and her right hand is on -X. Every shape is worked
out here from numbers, so nothing comes from a file, a show or another game.
"""

import math
import random

import bpy
from mathutils import Matrix, Vector

COLUMNS = 10  # chains of bones round the skirt
SKIRT_TOP, SKIRT_KNEE, SKIRT_HEM = 3.35, 1.95, 0.95
HIP = Vector((0.42, 0, 3.6))
KNEE_Z, ANKLE_Z = 1.95, 0.35
SHOULDER = Vector((0.6, 0.02, 5.78))  # narrow collarbones
ARM_OUT = math.radians(23)  # her arms are modelled held clear of the dress
ARM = 1.85  # upper arm and forearm each, so her fingertips hang at her knees
HEAD = Vector((0, -0.06, 6.88))  # middle of the head
MOUTH_Z, MOUTH_HALF = -0.36, 0.3

# Height, half width, half depth and how far forward the middle is. Narrow on top, heavy below.
DRESS = [
    (6.16, 0.2, 0.2, 0.0),
    (6.04, 0.34, 0.27, 0.0),
    (5.92, 0.55, 0.33, 0.0),
    (5.72, 0.68, 0.43, 0.02),
    (5.4, 0.76, 0.6, 0.08),
    (5.05, 0.82, 0.7, 0.13),
    (4.7, 0.93, 0.8, 0.16),
    (4.3, 1.08, 0.94, 0.17),
    (3.9, 1.17, 1.02, 0.13),
    (3.5, 1.2, 1.03, 0.07),
    (3.0, 1.19, 1.02, 0.03),
    (2.5, 1.2, 1.03, 0.0),
    (2.0, 1.24, 1.07, 0.0),
    (1.5, 1.3, 1.12, 0.0),
    (0.95, 1.37, 1.18, 0.0),
]

# Colour, roughness and how much the colour is broken up.
MATERIALS = {
    "Skin": ((0.40, 0.355, 0.31), 0.62, 0.16),
    "Hair": ((0.60, 0.53, 0.37), 0.75, 0.42),
    "Dress": ((0.012, 0.011, 0.014), 0.85, 0.5),
    "Cardigan": ((0.115, 0.03, 0.05), 0.95, 0.35),
    "Collar": ((0.42, 0.37, 0.27), 0.9, 0.35),
    "Stocking": ((0.05, 0.043, 0.045), 0.8, 0.4),
    "Shoe": ((0.012, 0.01, 0.01), 0.35, 0.3),
    "Eye": ((0.002, 0.002, 0.003), 0.08, 0.0),
    "Mouth": ((0.035, 0.004, 0.006), 0.5, 0.3),
    "Teeth": ((0.55, 0.45, 0.27), 0.4, 0.4),
    "Lips": ((0.11, 0.045, 0.045), 0.6, 0.2),
    "Wart": ((0.2, 0.09, 0.07), 0.6, 0.2),
    "Glow": ((1.0, 0.36, 0.03), 0.4, 0.0),
}


def spread(p, x):
    """Turns a point of an arm modelled straight down out to its resting angle."""
    s = Vector((SHOULDER.x * x, SHOULDER.y, SHOULDER.z))
    return s + Matrix.Rotation(-ARM_OUT * x, 3, "Y") @ (Vector(p) - s)


def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)


def bones():
    """Name, parent, head and tail of every bone. The body's names are Roblox's R15 part names."""
    out = [
        ("Root", None, (0, 0, 0), (0, 0, 0.6)),
        ("LowerTorso", "Root", (0, 0, 3.7), (0, 0, 4.6)),
        ("UpperTorso", "LowerTorso", (0, 0, 4.6), (0, 0, 6.05)),
        ("Head", "UpperTorso", (0, 0, 6.12), (0, 0, 7.6)),
        ("Jaw", "Head", (0, 0.1, 6.78), (0, -0.55, 6.36)),
    ]
    for side, x in (("Left", 1), ("Right", -1)):
        s = Vector((SHOULDER.x * x, SHOULDER.y, SHOULDER.z))
        e, w, tip = (spread(s - Vector((0, 0, d)), x) for d in (ARM, ARM * 2, ARM * 2 + 0.7))
        out += [
            (f"{side}UpperArm", "UpperTorso", s, e),
            (f"{side}LowerArm", f"{side}UpperArm", e, w),
            (f"{side}Hand", f"{side}LowerArm", w, tip),
        ]
        hip = Vector((HIP.x * x, 0, HIP.z))
        knee, ankle = Vector((hip.x, 0, KNEE_Z)), Vector((hip.x, 0, ANKLE_Z))
        out += [
            (f"{side}UpperLeg", "LowerTorso", hip, knee),
            (f"{side}LowerLeg", f"{side}UpperLeg", knee, ankle),
            (f"{side}Foot", f"{side}LowerLeg", ankle, ankle + Vector((0, -0.7, -0.2))),
        ]
    for i in range(COLUMNS):
        a, b, c = (skirt_point(i, z) for z in (SKIRT_TOP, SKIRT_KNEE, SKIRT_HEM))
        out += [(f"Skirt{i}A", "LowerTorso", a, b), (f"Skirt{i}B", f"Skirt{i}A", b, c)]
    return [(n, p, Vector(h), Vector(t)) for n, p, h, t in out]


def ring(z):
    """Half width, half depth and forward offset of the dress at a height."""
    for hi, lo in zip(DRESS, DRESS[1:]):
        if z >= lo[0]:
            t = (hi[0] - min(z, hi[0])) / (hi[0] - lo[0])
            return [hi[k] + (lo[k] - hi[k]) * t for k in (1, 2, 3)]
    return list(DRESS[-1][1:])


def skirt_angle(i):
    return 2 * math.pi * i / COLUMNS


def skirt_point(i, z):
    a = skirt_angle(i)
    w, d, f = ring(z)
    return Vector((math.sin(a) * w, -math.cos(a) * d - f, z))


class Mesh:
    """Collects points, faces, materials and bone weights for one object."""

    def __init__(self, name):
        self.name, self.points, self.faces, self.mats, self.weights, self.shades = name, [], [], [], [], []

    def point(self, p, weights, shade=1.0):
        self.points.append(Vector(p))
        self.shades.append(shade)
        self.weights.append(weights if isinstance(weights, dict) else {weights: 1.0})
        return len(self.points) - 1

    def face(self, ids, mat):
        self.faces.append(tuple(ids))
        self.mats.append(mat)

    def tube(self, path, radii, sides, mat, weigh, squash=1.0, shade=1.0):
        rings, normal = [], None
        for k, p in enumerate(path):
            along = (path[min(k + 1, len(path) - 1)] - path[max(k - 1, 0)]).normalized()
            if normal is None:
                normal = along.orthogonal()
                if abs(along.x) < 0.9:
                    normal = Vector((1, 0, 0))
            normal = (normal - along * normal.dot(along)).normalized()
            other = along.cross(normal)
            ids = []
            for s in range(sides):
                a = 2 * math.pi * s / sides
                q = p + (normal * math.cos(a) + other * math.sin(a) * squash) * radii[k]
                ids.append(self.point(q, weigh(q), shade))
            rings.append(ids)
        for a, b in zip(rings, rings[1:]):
            for s in range(sides):
                n = (s + 1) % sides
                self.face((a[s], a[n], b[n], b[s]), mat)
        self.face(reversed(rings[0]), mat)
        self.face(rings[-1], mat)

    def ball(self, centre, size, mat, weights, rows=8, cols=12):
        c = Vector(centre)
        top = self.point(c + Vector((0, 0, size[2])), weights)
        grid = []
        for r in range(1, rows):
            e = math.pi * r / rows
            grid.append([
                self.point(c + Vector((
                    math.sin(e) * math.cos(2 * math.pi * k / cols) * size[0],
                    math.sin(e) * math.sin(2 * math.pi * k / cols) * size[1],
                    math.cos(e) * size[2])), weights)
                for k in range(cols)
            ])
        end = self.point(c - Vector((0, 0, size[2])), weights)
        for k in range(cols):
            n = (k + 1) % cols
            self.face((top, grid[0][k], grid[0][n]), mat)
            for a, b in zip(grid, grid[1:]):
                self.face((a[k], b[k], b[n], a[n]), mat)
            self.face((grid[-1][k], end, grid[-1][n]), mat)

    def build(self, armature, materials):
        data = bpy.data.meshes.new(self.name)
        data.from_pydata(self.points, [], self.faces)
        used = sorted(set(self.mats))
        for m in used:
            data.materials.append(materials[m])
        for poly, m in zip(data.polygons, self.mats):
            poly.material_index = used.index(m)
            poly.use_smooth = True
        obj = bpy.data.objects.new(self.name, data)
        bpy.context.scene.collection.objects.link(obj)
        shade = data.attributes.new("Shade", "FLOAT", "POINT")
        shade.data.foreach_set("value", self.shades)
        for i, w in enumerate(self.weights):
            top = sorted(((v, n) for n, v in w.items() if v > 0.001), reverse=True)[:4]
            total = sum(v for v, _ in top)
            for v, n in top:
                group = obj.vertex_groups.get(n) or obj.vertex_groups.new(name=n)
                group.add([i], v / total, "REPLACE")
        obj.parent = armature
        obj.modifiers.new("Armature", "ARMATURE").object = armature
        return obj


def torso_weights(p):
    t = smooth(4.2, 5.0, p.z)
    return {"LowerTorso": 1 - t, "UpperTorso": t}


def dress_weights(p):
    if p.z >= SKIRT_TOP:
        return torso_weights(p)
    w, d, f = ring(p.z)
    turn = (math.atan2(p.x / w, -(p.y + f) / d) / (2 * math.pi) * COLUMNS) % COLUMNS
    i = int(turn) % COLUMNS
    share = turn - int(turn)
    hold = smooth(SKIRT_TOP, SKIRT_TOP - 0.35, p.z)
    low = smooth(SKIRT_KNEE + 0.35, SKIRT_KNEE - 0.35, p.z)
    out = {}
    for column, amount in ((i, 1 - share), ((i + 1) % COLUMNS, share)):
        out[f"Skirt{column}A"] = amount * (1 - low) * hold
        out[f"Skirt{column}B"] = amount * low * hold
    if hold < 1:
        out["LowerTorso"] = 1 - hold
    return out


def body(rng):
    m = Mesh("PrincipalBody")
    cols, rows = 40, 30
    zs = [DRESS[0][0] + (SKIRT_HEM - DRESS[0][0]) * (r / rows) for r in range(rows + 1)]
    tear = [rng.uniform(-0.08, 0.2) for _ in range(cols)]
    tear = [t + (0.35 if k in (7, 8, 22, 31) else 0) for k, t in enumerate(tear)]
    grid = []
    for r, z in enumerate(zs):
        line = []
        for c in range(cols):
            a = 2 * math.pi * c / cols
            w, d, f = ring(z)
            fold = 1 + 0.05 * smooth(4, 0.5, z) * math.sin(a * 10) + 0.012 * math.sin(a * 7 + z * 5)
            q = Vector((math.sin(a) * w * fold, -math.cos(a) * d * fold - f, z))
            weights = dress_weights(Vector((math.sin(a) * w, -math.cos(a) * d - f, z)))
            if r == rows:
                q.z += tear[c]
            line.append(m.point(q, weights))
        grid.append(line)
    for a, b in zip(grid, grid[1:]):
        for c in range(cols):
            n = (c + 1) % cols
            m.face((a[c], b[c], b[n], a[n]), "Dress")
    # The inside of the hem, so that she isn't hollow when it lifts.
    inner = []
    for z, k in ((SKIRT_HEM + 0.25, 0.95), (1.7, 0.9), (3.1, 0.8)):
        w, d, f = ring(z)
        inner.append([
            m.point((math.sin(a) * w * k, -math.cos(a) * d * k - f, z),
                    dress_weights(Vector((math.sin(a) * w, -math.cos(a) * d - f, z))))
            for a in (2 * math.pi * c / cols for c in range(cols))
        ])
    for a, b in zip([grid[-1]] + inner, inner):
        for c in range(cols):
            n = (c + 1) % cols
            m.face((a[c], b[c], b[n], a[n]), "Dress")

    # A shrunken knitted cardigan, open down the front.
    cc, cr = 64, 14
    shell = []
    for r in range(cr + 1):
        z = 5.93 + (4.05 - 5.93) * r / cr
        w, d, f = ring(z)
        gap = 0.3 + 0.5 * (r / cr) ** 1.3
        line = []
        for c in range(cc + 1):
            a = gap + (2 * math.pi - 2 * gap) * c / cc
            rib = 0.05 + 0.035 * (c % 2) + (0.03 if r == cr else 0)
            z2 = z + (rng.uniform(-0.05, 0.05) if r == cr else 0)
            q = Vector((math.sin(a) * (w + rib), -math.cos(a) * (d + rib) - f, z2))
            line.append(m.point(q, torso_weights(q)))
        shell.append(line)
    for a, b in zip(shell, shell[1:]):
        for c in range(cc):
            m.face((a[c], b[c], b[c + 1], a[c + 1]), "Cardigan")
    for edge in (0, cc):  # the button band
        path = [m.points[line[edge]].copy() for line in shell[2:]]
        m.tube(path, [0.05] * len(path), 5, "Cardigan", torso_weights)
    for k in range(4):  # buttons on her left side, the third is missing
        if k != 2:
            p = m.points[shell[2 + k * 3][0]]
            m.ball(p + Vector((0.02, -0.05, 0)), (0.055, 0.03, 0.055), "Collar", torso_weights(p), 5, 8)

    # A lace collar with rounded points.
    lace = []
    for r in range(4):
        line = []
        for c in range(33):
            a = 0.12 + (2 * math.pi - 0.24) * c / 32
            front = smooth(1.5, 0.2, min(a, 2 * math.pi - a))
            reach = r / 3 * (0.3 + 0.22 * front + (0.035 * (c % 2) if r == 3 else 0))
            w, d = 0.23 + reach, 0.23 + reach * 0.75
            q = Vector((math.sin(a) * w, -math.cos(a) * d, 6.2 - reach * (0.45 + 0.75 * front)))
            line.append(m.point(q, "UpperTorso"))
        lace.append(line)
    for a, b in zip(lace, lace[1:]):
        for c in range(32):
            m.face((a[c], b[c], b[c + 1], a[c + 1]), "Collar")

    m.ball((0, -0.31, 6.0), (0.1, 0.04, 0.12), "Wart", "UpperTorso", 7, 10)  # a brooch at her throat

    neck = [Vector((0, 0.02 + 0.03 * k, 6.0 + 0.085 * k)) for k in range(6)]

    def neck_weights(p):
        t = smooth(6.05, 6.5, p.z)
        return {"UpperTorso": 1 - t, "Head": t}

    m.tube(neck, [0.24, 0.21, 0.19, 0.2, 0.24, 0.3], 14, "Skin", neck_weights)
    for x in (-1, 1):  # cords in the neck
        m.tube([Vector((0.07 * x, -0.17, 6.08)), Vector((0.09 * x, -0.17, 6.18)), Vector((0.12 * x, -0.1, 6.3))],
               [0.03, 0.035, 0.03], 6, "Skin", neck_weights)

    for side, x in (("Left", 1), ("Right", -1)):
        limbs(m, side, x, rng)
    return m


def limbs(m, side, x, rng):
    s = Vector((SHOULDER.x * x, SHOULDER.y, SHOULDER.z))
    elbow, wrist = s.z - ARM, s.z - 2 * ARM

    def arm_weights(p):
        up = smooth(elbow - 0.16, elbow + 0.16, p.z)
        hand = smooth(wrist + 0.08, wrist - 0.08, p.z)
        chest = 0.6 * smooth(s.z - 0.15, s.z + 0.16, p.z)
        return {
            "UpperTorso": chest,
            f"{side}UpperArm": up * (1 - chest),
            f"{side}LowerArm": (1 - up) * (1 - hand),
            f"{side}Hand": hand,
        }

    first = len(m.points)
    steps = 22
    path, radii = [], []
    for k in range(steps + 1):
        t = k / steps
        z = s.z + 0.13 - t * (2 * ARM + 0.02)
        path.append(Vector((s.x - x * 0.1 * smooth(0.06, 0, t), s.y, z)))
        r = 0.23 - 0.06 * smooth(0, 0.35, t) + 0.03 * math.exp(-((t - 0.5) / 0.05) ** 2)
        radii.append(r * (0.72 if k == 0 else 1) + (0.022 if k % 2 else 0) - 0.02 * smooth(0.55, 0.9, t))
    radii[-1] += 0.05
    radii[-2] += 0.03
    m.tube(path, radii, 14, "Cardigan", arm_weights)

    # A bony hand with long fingers, half curled.
    hand = f"{side}Hand"
    w = Vector((s.x, s.y, wrist))
    m.tube([w + Vector((0, 0, 0.12)), w + Vector((0, 0, -0.03)), w + Vector((0, -0.02, -0.2)), w + Vector((0, -0.03, -0.38))],
           [0.095, 0.1, 0.17, 0.16], 10, "Skin", lambda p: arm_weights(p) if p.z > wrist else {hand: 1}, squash=0.5)
    for f in range(4):
        # Fingers side by side from front to back, curling in towards her thigh.
        y = -0.15 + 0.095 * f
        long = (0.52, 0.6, 0.57, 0.45)[f]
        base = w + Vector((0, y, -0.34))
        path = [base, base + Vector((-x * 0.03, -0.01, -0.38 * long)),
                base + Vector((-x * 0.13, -0.02, -0.74 * long)), base + Vector((-x * 0.27, -0.02, -0.98 * long))]
        m.tube(path, [0.05, 0.05, 0.042, 0.016], 6, "Skin", lambda p: {hand: 1})
    base = w + Vector((-x * 0.03, -0.13, -0.12))
    m.tube([base, base + Vector((-x * 0.07, -0.16, -0.15)), base + Vector((-x * 0.13, -0.19, -0.33))],
           [0.055, 0.05, 0.02], 6, "Skin", lambda p: {hand: 1})

    for k in range(first, len(m.points)):
        m.points[k] = spread(m.points[k], x)

    hx = HIP.x * x

    def leg_weights(p):
        up = smooth(KNEE_Z - 0.18, KNEE_Z + 0.18, p.z)
        foot = smooth(ANKLE_Z + 0.12, ANKLE_Z - 0.05, p.z)
        return {f"{side}UpperLeg": up, f"{side}LowerLeg": (1 - up) * (1 - foot), f"{side}Foot": foot}

    # The dress always hides her thighs, so her legs start just above the knee.
    zs = [2.36, 2.32, 2.26, 2.2, 2.12, 1.95, 1.78, 1.5, 1.2, 0.85, 0.55, 0.38, 0.22]
    rs = [0.06, 0.12, 0.17, 0.2, 0.22, 0.24, 0.26, 0.28, 0.26, 0.2, 0.16, 0.15, 0.15]
    m.tube([Vector((hx, 0, z)) for z in zs], rs, 12, "Stocking", leg_weights)
    foot = f"{side}Foot"
    shoe = [Vector((hx, y, z)) for y, z in ((0.3, 0.17), (0.2, 0.2), (0, 0.21), (-0.25, 0.17), (-0.5, 0.13), (-0.72, 0.12), (-0.85, 0.11))]
    m.tube(shoe, [0.1, 0.18, 0.2, 0.2, 0.21, 0.17, 0.07], 12, "Shoe", lambda p: {foot: 1}, squash=0.75)
    m.tube([Vector((hx, 0.17, 0.2)), Vector((hx, 0.17, 0.0))], [0.13, 0.12], 8, "Shoe", lambda p: {foot: 1})


def face_shape(x, z):
    """How far the face stands out, in studs, at a point left or right of and above its middle."""
    def bump(x0, z0, sx, sz, amount):
        return amount * math.exp(-(((x - x0) / sx) ** 2) - ((z - z0) / sz) ** 2)

    a = abs(x)

    def pair(x0, z0, sx, sz, amount):
        return amount * math.exp(-(((a - x0) / sx) ** 2) - ((z - z0) / sz) ** 2)

    out = bump(0, 0.27, 0.3, 0.07, 0.055)  # brow ridge
    out += pair(0.16, 0.235 + 0.25 * (a - 0.16), 0.13, 0.045, 0.06)  # angry brows, low in the middle
    out += pair(0.22, 0.09, 0.125, 0.105, -0.17)  # sunken eyes
    out += pair(0.2, -0.045, 0.11, 0.022, 0.03) + pair(0.21, -0.085, 0.12, 0.018, -0.025)  # eye bags
    out += bump(0, 0.08, 0.06, 0.13, 0.12) + bump(0, -0.1, 0.075, 0.085, 0.27)  # long nose
    out += bump(0, -0.16, 0.05, 0.04, 0.05) + pair(0.09, -0.15, 0.045, 0.045, 0.09)  # its tip and sides
    out += pair(0.34, -0.03, 0.12, 0.08, 0.075)  # cheekbones
    out += pair(0.33, -0.24, 0.08, 0.12, -0.085)  # hollow cheeks
    fold = 0.13 + 0.55 * max(0, -0.12 - z)
    out += -0.05 * smooth(-0.42, -0.34, z) * smooth(-0.08, -0.16, z) * math.exp(-(((a - fold) / 0.036) ** 2))  # nose to mouth
    out += pair(0.33, -0.48, 0.11, 0.12, 0.14)  # jowls
    out += pair(0.055, 0.27, 0.014, 0.07, -0.05)  # frown lines
    for k in range(3):  # crow's feet
        out += pair(0.4, 0.13 - 0.05 * k + (k - 1) * -0.3 * (a - 0.4), 0.06, 0.011, -0.03)
    out += bump(0, -0.61, 0.13, 0.08, 0.13)  # chin
    out += bump(0, -0.35, 0.24, 0.1, 0.045)  # lips stand out a little
    for k in range(4):  # lines across the forehead
        out += bump(0, 0.36 + 0.055 * k + 0.02 * math.cos(9 * x), 0.3, 0.014, -0.035)
    return out


def head(rng):
    m = Mesh("PrincipalHead")
    cols = 72
    # Closer rows across the face, with one exactly on the mouth.
    rows = [0.76 - 0.76 * (1 - math.cos(math.pi / 2 * k / 8)) * 1.0 for k in range(5)]
    z = rows[-1]
    while z > MOUTH_Z + 0.03:
        z -= 0.034
        rows.append(z)
    rows[-1] = MOUTH_Z
    mouth = len(rows) - 1
    while z > -0.66:
        z -= 0.036
        rows.append(z)
    rows += [-0.71, -0.75]

    def place(col, z):
        # More columns at the front than at the back.
        t = col / cols * 2 - 1
        a = math.pi * (0.55 * t + 0.45 * t ** 3)
        flat = math.sqrt(max(0, 1 - (z / 0.77) ** 2)) ** 0.8
        jaw = 1 - 0.1 * smooth(-0.1, -0.7, z) - 0.05 * smooth(0.1, 0.6, z)
        p = Vector((math.sin(a) * 0.57 * flat * jaw, -math.cos(a) * 0.6 * flat, z))
        front = smooth(0.1, 0.65, math.cos(a))
        p.y -= face_shape(p.x, z) * front
        p.z -= 0.085 * front * min(1.4, abs(p.x) / MOUTH_HALF) ** 2 * math.exp(-(((z - MOUTH_Z) / 0.16) ** 2))
        if front:
            p.y += 0.012 * front * math.sin(p.x * 71) * math.sin(z * 53)  # loose skin
        return p

    def jaw_share(p):
        # The lower lip and chin follow the jaw, less and less towards the corners and the ears.
        side = 1 - smooth(MOUTH_HALF * 0.35, MOUTH_HALF * 1.0, abs(p.x)) ** 1.5
        deep = smooth(MOUTH_Z - 0.38, MOUTH_Z - 0.1, p.z)
        wide = 1 - smooth(0.32, 0.58, abs(p.x))
        ahead = smooth(0.1, -0.25, p.y)
        return max(side * deep, (1 - deep) * wide, side) * ahead

    def weigh(p, lower):
        t = jaw_share(p) if lower else 0
        return {"Head": 1 - t, "Jaw": t}

    def shade(p):
        # Bruised sockets, hollow cheeks and a stained mouth.
        if p.y > 0:
            return 1.0
        a = abs(p.x)
        eye = math.exp(-(((a - 0.21) / 0.15) ** 2) - ((p.z - 0.07) / 0.13) ** 2)
        cheek = math.exp(-(((a - 0.36) / 0.1) ** 2) - ((p.z + 0.26) / 0.16) ** 2)
        lips = math.exp(-((p.x / 0.33) ** 2) - ((p.z - MOUTH_Z + 0.02) / 0.09) ** 2)
        return max(0.12, 1 - 0.88 * eye - 0.4 * cheek - 0.5 * lips)

    top = m.point(HEAD + Vector((0, 0, 0.775)), "Head")
    grid, lips = [], None
    for r, z in enumerate(rows):
        line = [place(c, z) for c in range(cols)]
        grid.append([m.point(HEAD + p, weigh(p, z < MOUTH_Z), shade(p)) for p in line])
        if r == mouth:
            # The mouth is a slit: the same row again for the lower lip.
            lips = [m.point(HEAD + p, weigh(p, True), shade(p)) if abs(p.x) < MOUTH_HALF and p.y < -0.2 else grid[-1][c]
                    for c, p in enumerate(line)]
    chin = m.point(HEAD + Vector((0, -0.1, -0.79)), {"Head": 0.5, "Jaw": 0.5})
    for c in range(cols):
        n = (c + 1) % cols
        m.face((top, grid[0][c], grid[0][n]), "Skin")
        for r, (a, b) in enumerate(zip(grid, grid[1:])):
            above = lips if r == mouth else a
            m.face((above[c], b[c], b[n], above[n]), "Skin")
        m.face((grid[-1][c], chin, grid[-1][n]), "Skin")

    # Lips, and a dark throat behind them that stretches with the jaw.
    slit = [c for c in range(cols) if lips[c] != grid[mouth][c]]
    slit = [slit[0] - 1] + slit + [slit[-1] + 1]
    for ids, up in (([grid[mouth][c] for c in slit], 1), ([lips[c] for c in slit], -1)):
        path = [m.points[i] + Vector((0, 0, up * 0.022 * math.sin(math.pi * k / (len(ids) - 1)))) for k, i in enumerate(ids)]
        share = [m.weights[i] for i in ids]
        size = [0.012 + 0.02 * math.sin(math.pi * k / (len(path) - 1)) for k in range(len(path))]
        before = len(m.points)
        m.tube(path, size, 6, "Lips", lambda p: "Head")
        for k, w in enumerate(share):
            for s in range(6):
                m.weights[before + k * 6 + s] = w
    layers = []
    for depth, narrow in ((0.012, 1.0), (0.12, 0.98), (0.38, 0.7)):
        upper, lower = [], []
        for c in slit:
            for ids, out, lift in ((grid[mouth], upper, 1), (lips, lower, -1)):
                p = m.points[ids[c]] - HEAD
                q = Vector((p.x * narrow, p.y + depth, p.z + lift * 0.0))
                out.append(m.point(HEAD + q, m.weights[ids[c]]))
        layers.append((upper, lower))
    for (u, l), (u2, l2) in zip(layers, layers[1:]):
        for k in range(len(slit) - 1):
            m.face((u[k], u[k + 1], u2[k + 1], u2[k]), "Mouth")
            m.face((l[k], l2[k], l2[k + 1], l[k + 1]), "Mouth")
    u, l = layers[-1]
    for k in range(len(slit) - 1):
        m.face((u[k], u[k + 1], l[k + 1], l[k]), "Mouth")

    # Small pointed teeth, uneven, hidden while her mouth is shut.
    for upper in (True, False):
        count = 11 if upper else 9
        for k in range(count):
            t = (k + 0.5) / count * 2 - 1
            x = t * MOUTH_HALF * 0.78
            near = min(slit, key=lambda c: abs(m.points[grid[mouth][c]].x - x))
            lip = m.points[grid[mouth][near]]
            w = {"Head": 1} if upper else m.weights[lips[near]]
            long = rng.uniform(0.11, 0.16) * (1 - 0.35 * abs(t)) * (1 if upper else 0.8)
            base = Vector((x, lip.y + (0.085 if upper else 0.11), lip.z + (0.03 if upper else -0.04)))
            tip = base + Vector((rng.uniform(-0.012, 0.012), 0.012, (-1 if upper else 1) * long))
            m.tube([base, base.lerp(tip, 0.45), tip], [0.03, 0.026, 0.004], 5, "Teeth", lambda p, w=w: w)

    for x in (-1, 1):
        eye = HEAD + Vector((0.215 * x, -0.4, 0.095))
        m.ball(eye, (0.115, 0.1, 0.09), "Eye", "Head", 8, 12)
        # Heavy lids that slope down to the nose.
        lid = [eye + Vector((k * 0.125 * x, -0.075 - 0.04 * (1 - k * k), 0.04 + 0.045 * k + 0.018 * (1 - k * k))) for k in (-1, -0.5, 0, 0.5, 1)]
        m.tube(lid, [0.018, 0.032, 0.036, 0.032, 0.018], 6, "Skin", lambda p: "Head", shade=0.35)
        bag = [eye + Vector((k * 0.12 * x, -0.06 - 0.035 * (1 - k * k), -0.05 - 0.035 * (1 - k * k))) for k in (-1, -0.5, 0, 0.5, 1)]
        m.tube(bag, [0.014, 0.024, 0.028, 0.024, 0.014], 6, "Skin", lambda p: "Head", shade=0.45)
        ear = HEAD + Vector((0.55 * x, 0.02, 0.0))
        m.ball(ear, (0.06, 0.1, 0.16), "Skin", "Head", 7, 8)
        m.ball(ear + Vector((0.03 * x, -0.02, -0.19)), (0.04, 0.04, 0.04), "Collar", "Head", 5, 8)

    m.ball(HEAD + Vector((-0.075, -0.83, -0.075)), (0.042, 0.042, 0.042), "Wart", "Head", 6, 8)
    return m


def glow(_rng):
    """The points of light in her eyes, on their own so that they can be a glowing material."""
    m = Mesh("PrincipalGlow")
    for x in (-1, 1):
        m.ball(HEAD + Vector((0.203 * x, -0.494, 0.095)), (0.027, 0.014, 0.027), "Glow", "Head", 5, 8)
    return m


def hair(rng):
    m = Mesh("PrincipalHair")
    cols, rows = 36, 14
    grid = []
    top = m.point(HEAD + Vector((0, 0.05, 0.9)), "Head")
    for r in range(1, rows + 1):
        line = []
        for c in range(cols):
            a = 2 * math.pi * c / cols
            front = smooth(0.05, 0.75, math.cos(a))
            end = 2.15 - 1.15 * front  # the hairline: high in front, down to the nape behind
            e = end * r / rows
            lump = 1.05 + 0.05 * math.sin(a * 9 + r * 1.1) + 0.035 * math.sin(a * 17 - r * 2) + rng.uniform(-0.012, 0.012)
            lump += 0.04 - 0.09 * smooth(rows - 3, rows, r) * (1 - front)
            p = Vector((math.sin(a) * math.sin(e) * 0.6, -math.cos(a) * math.sin(e) * 0.64 + 0.04, math.cos(e) * 0.8))
            line.append(m.point(HEAD + p * lump, "Head"))
        grid.append(line)
    for c in range(cols):
        n = (c + 1) % cols
        m.face((top, grid[0][c], grid[0][n]), "Hair")
        for a, b in zip(grid, grid[1:]):
            m.face((a[c], b[c], b[n], a[n]), "Hair")

    # A bun coming undone: one thick coil and what has slipped out of it.
    centre = HEAD + Vector((0.05, 0.3, 0.88))
    m.ball(centre, (0.3, 0.28, 0.24), "Hair", "Head", 8, 14)
    coil = []
    for k in range(34):
        a = k * 0.42
        r = 0.31 - 0.006 * k
        coil.append(centre + Vector((math.cos(a) * r, math.sin(a) * r, -0.13 + 0.011 * k)))
    m.tube(coil, [0.075] * len(coil), 6, "Hair", lambda p: "Head")

    def curl(start, out, long, loose, thick):
        side = out.cross(Vector((0, 0, 1))).normalized()
        phase, turn = rng.uniform(0, 6.28), rng.uniform(3, 6)
        path, steps = [], 9
        for k in range(steps + 1):
            t = k / steps
            q = start + (out * 0.32 * math.sin(t * 1.9) + Vector((0, 0, -1)) * 0.9 * t ** 1.4) * long
            q += (side * math.cos(phase + turn * t) + Vector((0, 0, 1)) * math.sin(phase + turn * t)) * loose * t
            path.append(q)
        m.tube(path, [thick * (1 - 0.85 * (k / steps) ** 2) for k in range(steps + 1)], 4, "Hair", lambda p: "Head")

    def swirl(d, size, thick):
        # A set curl lying on the scalp: a flat spiral that lifts in the middle.
        at = HEAD + Vector((d.x * 0.63, d.y * 0.67 + 0.04, d.z * 0.84))
        u = d.cross(Vector((0.1, 0.2, 1))).normalized()
        v = d.cross(u)
        start, way = rng.uniform(0, 6.28), rng.choice((-1, 1))
        path = []
        for k in range(10):
            t = k / 9
            a, r = start + way * t * 8.2, size * (1 - 0.95 * t)
            path.append(at + (u * math.cos(a) + v * math.sin(a)) * r + d * (0.03 + 0.09 * t))
        m.tube(path, [thick * (0.45 + 0.55 * math.sin(math.pi * min(1, 0.2 + 0.8 * k / 9))) for k in range(10)], 4,
               "Hair", lambda p: "Head")

    count = 92
    for k in range(count):
        # Spread evenly over the scalp, and none on her face.
        z = 1 - 1.45 * (k + 0.5) / count
        a = k * 2.39996 + rng.uniform(-0.12, 0.12)
        flat = math.sqrt(1 - z * z)
        d = Vector((math.sin(a) * flat, -math.cos(a) * flat, z))
        if d.y < -0.35 and z < 0.62 or d.y < -0.05 and z < 0.1:
            continue
        swirl(d, rng.uniform(0.12, 0.17), rng.uniform(0.06, 0.08))
    for c in range(-13, 14):  # smaller curls along the hairline, over the edge
        p = m.points[grid[-1][c % cols]] - HEAD
        swirl(Vector((p.x / 0.66, (p.y - 0.04) / 0.7, p.z / 0.88)), rng.uniform(0.08, 0.12), rng.uniform(0.045, 0.06))
    for k in range(46):  # flyaway wisps
        a = rng.uniform(0.75, 2 * math.pi - 0.75)
        e = rng.uniform(0.3, 1.7)
        d = Vector((math.sin(a) * math.sin(e), -math.cos(a) * math.sin(e), math.cos(e)))
        start = HEAD + Vector((d.x * 0.64, d.y * 0.68 + 0.04, d.z * 0.85))
        curl(start, d, rng.uniform(0.2, 0.45), rng.uniform(0.02, 0.05), rng.uniform(0.007, 0.013))
    for x, long in ((-0.42, 0.7), (0.45, 0.55), (-0.36, 0.5)):  # strands across her temples
        curl(HEAD + Vector((x, -0.4, 0.42)), Vector((x, -0.25, 0.0)).normalized(), long, 0.04, 0.011)
    for k in range(10):
        a = rng.uniform(0, 6.28)
        d = Vector((math.cos(a), math.sin(a), rng.uniform(0.1, 0.9))).normalized()
        curl(centre + d * 0.24, d, rng.uniform(0.2, 0.4), 0.05, 0.01)
    return m


def make_materials():
    out = {}
    for name, (colour, rough, mottle) in MATERIALS.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        tree = mat.node_tree
        shader = tree.nodes["Principled BSDF"]
        shader.inputs["Roughness"].default_value = rough
        shader.inputs["Base Color"].default_value = (*colour, 1)
        if name == "Glow":
            shader.inputs["Emission Color"].default_value = (*colour, 1)
            shader.inputs["Emission Strength"].default_value = 6
        if mottle:
            coords = tree.nodes.new("ShaderNodeTexCoord")
            noise = tree.nodes.new("ShaderNodeTexNoise")
            noise.inputs["Scale"].default_value = 5 if name in ("Skin", "Dress") else 16
            noise.inputs["Detail"].default_value = 8
            ramp = tree.nodes.new("ShaderNodeValToRGB")
            ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.3, 0.7
            dark = [v * (1 - mottle * 1.6 if mottle < 0.6 else 0.1) for v in colour]
            if name == "Skin":
                dark = [0.24, 0.165, 0.165]  # thin, bruised-looking skin
            ramp.color_ramp.elements[0].color = (*[max(0, v) for v in dark], 1)
            ramp.color_ramp.elements[1].color = (*[min(1, v * (1 + mottle * 0.5)) for v in colour], 1)
            tree.links.new(coords.outputs["Object"], noise.inputs["Vector"])
            tree.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
            colour_out = ramp.outputs["Color"]
            if name in ("Skin", "Cardigan", "Hair", "Collar"):
                # Dirt and shadow gather in the creases.
                shape = tree.nodes.new("ShaderNodeNewGeometry")
                crease = tree.nodes.new("ShaderNodeValToRGB")
                low, high = (0.42, 0.5) if name == "Skin" else (0.4, 0.53)
                crease.color_ramp.elements[0].position, crease.color_ramp.elements[1].position = low, high
                crease.color_ramp.elements[0].color = (0.2, 0.12, 0.11, 1) if name == "Skin" else (0.22, 0.2, 0.17, 1)
                mix = tree.nodes.new("ShaderNodeMixRGB")
                mix.blend_type = "MULTIPLY"
                mix.inputs["Fac"].default_value = 0.85
                tree.links.new(shape.outputs["Pointiness"], crease.inputs["Fac"])
                tree.links.new(colour_out, mix.inputs["Color1"])
                tree.links.new(crease.outputs["Color"], mix.inputs["Color2"])
                colour_out = mix.outputs["Color"]
            painted = tree.nodes.new("ShaderNodeAttribute")
            painted.attribute_name = "Shade"
            tint = tree.nodes.new("ShaderNodeValToRGB")
            tint.color_ramp.elements[0].color = (0.1, 0.045, 0.055, 1)
            both = tree.nodes.new("ShaderNodeMixRGB")
            both.blend_type = "MULTIPLY"
            both.inputs["Fac"].default_value = 1
            tree.links.new(painted.outputs["Fac"], tint.inputs["Fac"])
            tree.links.new(colour_out, both.inputs["Color1"])
            tree.links.new(tint.outputs["Color"], both.inputs["Color2"])
            tree.links.new(both.outputs["Color"], shader.inputs["Base Color"])
        out[name] = mat
    return out


def make_armature():
    data = bpy.data.armatures.new("PrincipalRig")
    obj = bpy.data.objects.new("Principal", data)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    for name, parent, a, b in bones():
        bone = data.edit_bones.new(name)
        bone.head, bone.tail = a, b
        if parent:
            bone.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def build():
    """Empties the scene and builds her. Returns the armature and her meshes."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rng = random.Random(60)
    armature = make_armature()
    materials = make_materials()
    meshes = [part(rng).build(armature, materials) for part in (body, head, hair, glow)]
    return armature, meshes
