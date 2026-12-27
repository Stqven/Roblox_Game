#!/usr/bin/env python3
"""Generates the school kit's dim test hallway and its greybox twin, and checks them.

Usage: python3 tools/kit/build_hallway.py          check, then write tests/school-kit/map
       python3 tools/kit/build_hallway.py --check  check, and fail if the committed files are stale

Coordinates are studs: X east, Z south (north is -Z). Boxes are (x0, x1, y0, y1, z0, z1). The floor
is y = 0. Everything uses built-in Roblox materials, so nothing is uploaded. Edit the layout below
and run this again; never edit the output by hand.
"""

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "map"))

from build_map import EPS, ROOT, Box, number, overlap, part  # noqa: E402

MAP_DIR = ROOT / "tests" / "school-kit" / "map"
PREFIX = "SchoolKit_"
GREY_X = 400  # the greybox twin stands this far east

# ---------------------------------------------------------------------------
# The look, in one place. The lighting and colour grading are in school-kit.project.json.
# Colours are dirty and dull, with no red or maroon anywhere.

SUBFLOOR = (34, 32, 27)
TILE = (112, 108, 92)  # plain concrete-like floor tiles
TILE_SHADES = (0.75, 1.08)  # each tile is somewhere between
TILE_REFLECTANCE = 0.03
WALL = (122, 118, 98)
ALCOVE_WALL = (64, 62, 52)  # the room behind the doorway stays darker
BAND = (38, 58, 54)  # grimy dark blue-green
LOCKER = (48, 84, 90)
DOOR_SHADE = 0.8  # doors against that colour
LOCKER_INSIDE = (12, 15, 15)
CEILING = (104, 100, 84)
CEILING_SHADES = (0.65, 1.05)
FALLEN = (96, 92, 78)
GRID = (82, 82, 74)
VOID = (7, 7, 7)
WOOD = (66, 52, 37)
METAL = (96, 98, 93)
PIPE = (84, 66, 52)
PAPER = (150, 144, 120)
PLATE = (30, 40, 38)  # number plates
SIGN = (20, 23, 22)  # the other dark plates
PAINT = (196, 190, 160)  # lettering
NUMBER_PAINT = (176, 172, 146)  # locker numbers
MARKER = (214, 176, 40)  # the yellow of a slide gap
MARKER_EDGE = (20, 20, 20)

# Soft grime, drawn with gradient frames on clear panels, so that nothing is uploaded.
DIRT = (20, 19, 14)
WATER = (50, 42, 28)
RUST = (64, 44, 30)
GRIME_PPS = 24  # pixels per stud on a grime panel
TOP_SHADE = (8.4, 0.55)  # the shadow under the ceiling: how far down it reaches, its see-through
FOOT_SHADE = (3.2, 0.25)  # the dirt at the foot of a wall: how high, its see-through at the floor
WATER_LOWEST = 7  # no water streak comes further down than this
CLUSTER_STREAKS = 5
STREAK_PIXELS = (4, 22)  # wide
STREAK_SEE_THROUGH = (0.66, 0.86)
RUST_DRIPS, VENT_DRIPS = 22, 6  # for each bank

# Lettering follows the light of the room almost wholly.
TEXT_INFLUENCE = 0.85
MIN_CONTRAST = 4.5
PPS = 80
TEXT_SIZE = 80  # signs and labels: a line of text is 1 stud high
NUMBER_SIZE = 58  # locker numbers
# The digit height of Source Sans Pro Bold as a share of its line height, read from the font file.
DIGIT_RATIO = 647 / 1257
MIN_DIGIT = 0.35  # studs: about 12 pixels at 15 studs on a screen 720 high

MAX_PARTS = 900
MAX_LIGHTS = 6
MAX_SHADOW_LIGHTS = 1
MAX_FRAMES = 250  # grime frames, for the phone
MAX_LIGHT_GAP = 14  # studs along the hall between working lamps, and from the ends
RUNNING_LINE = 5  # clutter taller than a sheet of paper stays at least this far from the middle

# ---------------------------------------------------------------------------
# Fixtures, for any room of the school. A working one is tagged for the client's flicker.

FIXTURES = {
    # kind: casts shadows, or None for a dead lamp
    "steady": False,
    "shadowed": True,
    "flicker": False,
    "dead": None,
}
FLICKER_TAG = "SchoolKitFlicker"
LAMP_COLOUR = (222, 226, 180)
LAMP_BRIGHTNESS = 1.7  # at full strength
LAMP_RANGE, LAMP_ANGLE = 19, 80
LENS_LIT = (142, 137, 108)  # at full strength
LENS_DARK = (22, 20, 14)  # what a lit lens fades towards as its strength falls
LENS_DEAD = (36, 36, 32)

# ---------------------------------------------------------------------------
# Layout

# The colliding shell, the same in both halls. name: (box, role)
SHELL = {
    "Floor": ((-10, 10, -1, 0, -40, 0), "floor"),
    "Ceiling": ((-12, 12, 14, 15, -42, 2), "void"),
    "EndNorth": ((-12, 12, 0, 14, -42, -40), "wall"),
    "EndSouth": ((-12, 12, 0, 14, 0, 2), "wall"),
    "West1": ((-12, -10, 0, 14, -4, 0), "wall"),
    "West2": ((-12, -10, 0, 14, -24, -16), "wall"),
    "West3": ((-12, -10, 0, 14, -40, -36), "wall"),
    "WestOver1": ((-12, -10, 7, 14, -16, -4), "wall"),
    "WestOver2": ((-12, -10, 7, 14, -36, -24), "wall"),
    "Bank1": ((-12, -10, 0, 7, -16, -4), "bank"),
    "Bank2": ((-12, -10, 0, 7, -36, -24), "bank"),
    "East1": ((10, 12, 0, 14, -3, 0), "wall"),
    "East2": ((10, 12, 0, 14, -17, -13), "wall"),
    "East3": ((10, 12, 0, 14, -26, -25), "wall"),
    "East4": ((10, 12, 0, 14, -40, -38), "wall"),
    "OverDoor": ((10, 12, 10, 14, -13, -3), "wall"),
    "UnderWindow": ((10, 12, 0, 3.5, -25, -17), "wall"),
    "OverWindow": ((10, 12, 7.5, 14, -25, -17), "wall"),
    "Bank3": ((10, 12, 0, 7, -38, -26), "bank"),
    "OverBank3": ((10, 12, 7, 14, -38, -26), "wall"),
    "AlcoveFloor": ((10, 16, -1, 0, -15, -1), "floor"),
    "AlcoveBack": ((14, 16, 0, 14, -15, -1), "alcove"),
    "AlcoveNorth": ((12, 14, 0, 14, -15, -13), "alcove"),
    "AlcoveSouth": ((12, 14, 0, 14, -3, -1), "alcove"),
    "AlcoveCeiling": ((12, 16, 14, 15, -15, -1), "void"),
    "WindowPane": ((10.8, 11.2, 3.5, 7.5, -25, -17), "pane"),
    "WindowBack": ((12, 12.5, 3, 8, -25.5, -16.5), "night"),
}

# name: (x of the wall face, way out of the wall, z from, z to, first number)
BANKS = {
    "Bank1": (-10, 1, -16, -4, 101),
    "Bank2": (-10, 1, -36, -24, 109),
    "Bank3": (10, -1, -38, -26, 117),
}
# Lockers hanging open (number: degrees) and ones with the foot of the door stove in.
OPEN = {103: 24, 111: 20, 120: 30}  # not so far that its number is squashed
DENTED = (106, 113, 122)
DENT_HEIGHT, DENT_DEGREES = 2.8, 4

GRID_Y = 13.2  # the underside of the ceiling grid
# Ceiling cells are (column 0 to 4 from the west, row 0 to 9 from the south).
# cell: (kind, strength)
LAMPS = {
    (2, 0): ("dead", 0),
    (2, 1): ("steady", 1.0),
    (2, 2): ("flicker", 0.45),
    (2, 4): ("steady", 0.8),
    (2, 5): ("dead", 0),
    (2, 7): ("shadowed", 0.75),
    (2, 8): ("flicker", 0.4),
}
MISSING_TILES = ((1, 2), (3, 4), (2, 3), (4, 6), (0, 8), (1, 8), (3, 9), (4, 1))
SAGGING_TILES = {(1, 4): 7, (3, 2): -6, (0, 5): 9, (1, 6): -8, (3, 7): 5}
HANGING_TILE = (3, 5)

# The sample slide gap marker: painted on the wall between banks 1 and 2, with no hole.
MARKER_Z = (-23, -17)

# ---------------------------------------------------------------------------
# Parts


def rgb(colour):
    return [round(c / 255, 6) for c in colour]


def shade(colour, factor):
    return tuple(min(255, round(c * factor)) for c in colour)


def matmul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def rotation(axis, degrees):
    c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
    return {
        "x": [[1, 0, 0], [0, c, -s], [0, s, c]],
        "y": [[c, 0, s], [0, 1, 0], [-s, 0, c]],
        "z": [[c, -s, 0], [s, c, 0], [0, 0, 1]],
    }[axis]


def turn(entry, axis, degrees, pivot):
    """Rotates a part about a line through pivot, parallel to an axis."""
    frame = entry["properties"]["CFrame"]
    matrix = rotation(axis, degrees)
    offset = [frame[i] - pivot[i] for i in range(3)]
    old = [frame[3:6], frame[6:9], frame[9:12]]
    frame[:3] = [
        number(pivot[i] + sum(matrix[i][k] * offset[k] for k in range(3))) for i in range(3)
    ]
    frame[3:] = [round(v, 6) for row in matmul(matrix, old) for v in row]
    return entry


class Hall:
    def __init__(self, prefix, dx=0):
        self.prefix, self.dx = prefix, dx
        self.parts = []

    def add(self, name, box, colour, material="SmoothPlastic", solid=False, **properties):
        x0, x1, y0, y1, z0, z1 = box
        box = (x0 + self.dx, x1 + self.dx, y0, y1, z0, z1)
        if not solid:
            properties.setdefault("CastShadow", False)
        entry = part(
            PREFIX + self.prefix + name, box, colour, solid=solid, Material=material, **properties
        )
        self.parts.append(entry)
        return entry

    def disc(self, name, centre, radius, thick, axis, colour, material, **properties):
        """A round flat patch or a rod, with its round faces across the axis."""
        x, y, z = centre
        half = {"x": (thick / 2, radius, radius), "y": (radius, thick / 2, radius),
                "z": (radius, radius, thick / 2)}[axis]  # fmt: skip
        box = (x - half[0], x + half[0], y - half[1], y + half[1], z - half[2], z + half[2])
        entry = self.add(name, box, colour, material, Shape="Cylinder", **properties)
        # A cylinder runs along its own X, so turn that to the axis asked for.
        entry["properties"]["Size"] = [number(thick), number(2 * radius), number(2 * radius)]
        entry["properties"]["CFrame"][3:] = {
            "x": [1, 0, 0, 0, 1, 0, 0, 0, 1],
            "y": [0, -1, 0, 1, 0, 0, 0, 0, 1],
            "z": [0, 0, 1, 0, 1, 0, -1, 0, 0],
        }[axis]
        return entry


def fixture(hall, name, x, y, z, kind, strength=1):
    """A recessed ceiling lamp 3.84 square with its underside at y. Any room can use it."""
    for n, box in enumerate((
        (x - 1.92, x - 1.6, y, y + 0.45, z - 1.92, z + 1.92),
        (x + 1.6, x + 1.92, y, y + 0.45, z - 1.92, z + 1.92),
        (x - 1.6, x + 1.6, y, y + 0.45, z - 1.92, z - 1.6),
        (x - 1.6, x + 1.6, y, y + 0.45, z + 1.6, z + 1.92),
    ), 1):  # fmt: skip
        hall.add("%sHousing%d" % (name, n), box, shade(METAL, 0.7), "Metal")
    shadows = FIXTURES[kind]
    lit = shadows is not None
    lens_colour = tuple(round(a + (b - a) * strength) for a, b in zip(LENS_DARK, LENS_LIT))
    extra = {"Tags": [FLICKER_TAG]} if kind == "flicker" else {}
    lens = hall.add(
        name + "Lens", (x - 1.6, x + 1.6, y + 0.25, y + 0.3, z - 1.6, z + 1.6),
        lens_colour if lit else LENS_DEAD, "Neon" if lit else "Glass", **extra,
    )  # fmt: skip
    if lit:
        lens["children"] = [
            {
                "name": "Lamp",
                "className": "SurfaceLight",
                "properties": {
                    "Face": "Bottom",
                    "Color": rgb(LAMP_COLOUR),
                    "Brightness": number(LAMP_BRIGHTNESS * strength),
                    "Range": LAMP_RANGE,
                    "Angle": LAMP_ANGLE,
                    "Shadows": shadows,
                },
            }
        ]


class Grime:
    """A clear panel on a wall, carrying soft marks. Any room can use it.

    face is the way the panel looks: "Right" (+X) and "Left" (-X) for a wall that runs along z,
    "Back" (+Z) and "Front" (-Z) for one that runs along x. at is where the panel stands, and lo,
    hi, y0 and y1 are its edges along the wall and in height.
    """

    def __init__(self, hall, name, face, at, lo, hi, y0, y1):
        self.face, self.lo, self.hi, self.y0, self.y1 = face, lo, hi, y0, y1
        thin = (at - 0.01, at + 0.01)
        box = (*thin, y0, y1, lo, hi) if face in ("Right", "Left") else (lo, hi, y0, y1, *thin)
        entry = hall.add(name, box, None, Transparency=1)
        self.frames = []
        entry["children"] = [
            {
                "name": "Grime",
                "className": "SurfaceGui",
                "properties": {
                    "Face": face,
                    "SizingMode": "PixelsPerStud",
                    "PixelsPerStud": GRIME_PPS,
                    "LightInfluence": 1,
                },
                "children": self.frames,
            }
        ]

    def mark(self, a, b, low, high, colour, top, bottom):
        """A mark from a to b along the wall, fading from see-through top to see-through bottom."""
        a, b = max(a, self.lo), min(b, self.hi)
        low, high = max(low, self.y0), min(high, self.y1)
        if b - a <= 0 or high - low <= 0:
            return
        # Across the panel as its viewer sees it.
        left = self.hi - b if self.face in ("Right", "Front") else a - self.lo
        keys = [{"time": t, "value": round(v, 3), "envelope": 0} for t, v in ((0, top), (1, bottom))]
        place = lambda u, v: {"UDim2": [[0, round(u * GRIME_PPS)], [0, round(v * GRIME_PPS)]]}
        self.frames.append(
            {
                "name": "Mark",
                "className": "Frame",
                "properties": {
                    "BackgroundColor3": rgb(colour),
                    "BorderSizePixel": 0,
                    "Position": place(left, self.y1 - high),
                    "Size": place(b - a, high - low),
                },
                "children": [
                    {
                        "name": "Fade",
                        "className": "UIGradient",
                        "properties": {
                            "Rotation": 90,
                            "Transparency": {"NumberSequence": {"keypoints": keys}},
                        },
                    }
                ],
            }
        )

    def top_shade(self, a, b, floor):
        """The shadow under the ceiling, down to floor at the lowest. One slope wherever it stops."""
        reach, see = TOP_SHADE
        low = max(reach, floor)
        fade = see + (1 - see) * (GRID_Y - low) / (GRID_Y - reach)
        self.mark(a, b, low, GRID_Y, DIRT, see, fade)

    def streaks(self, rng, at, floor, colour):
        """A cluster of runs from the ceiling, none below floor."""
        for _ in range(CLUSTER_STREAKS):
            wide = rng.uniform(*STREAK_PIXELS) / GRIME_PPS
            a = at + rng.uniform(-0.75, 0.75) - wide / 2
            drop = (GRID_Y - max(floor, WATER_LOWEST)) * rng.uniform(0.35, 1)
            self.mark(a, a + wide, GRID_Y - drop, GRID_Y, colour, rng.uniform(*STREAK_SEE_THROUGH), 1)


def out_from(face, way, near, far):
    """The x range from near to far studs out of a wall face. Below zero is inside the wall."""
    return tuple(sorted((face + way * near, face + way * far)))


def lettering(entry, face, labels):
    entry["children"] = [
        {
            "name": "Lettering",
            "className": "SurfaceGui",
            "properties": {
                "Face": face,
                "SizingMode": "PixelsPerStud",
                "PixelsPerStud": PPS,
                "LightInfluence": TEXT_INFLUENCE,
            },
            "children": labels,
        }
    ]


def label(text, colour, **properties):
    props = {
        "Size": {"UDim2": [[1, 0], [1, 0]]},
        "BackgroundTransparency": 1,
        "Font": "SourceSansBold",
        "Text": text,
        "TextColor3": rgb(colour),
    }
    props.update(properties)
    return {"name": "Label", "className": "TextLabel", "properties": props}


def lockers(hall, rng, bank, face, way, z0, z1, first):
    """A recessed bank: an inside, a surround, and doors set back from the wall face."""
    hall.add(bank + "_Inside", (*out_from(face, way, -1.3, -1.2), 0.5, 6.8, z0, z1), LOCKER_INSIDE)
    hall.add(bank + "_Kick", (*out_from(face, way, -0.2, -0.05), 0, 0.5, z0, z1), shade(LOCKER, 0.4), "Metal")  # fmt: skip
    hall.add(bank + "_Head", (*out_from(face, way, -0.25, 0.05), 6.8, 7, z0, z1), shade(METAL, 0.6), "Metal")  # fmt: skip
    for i in range(int(round((z1 - z0) / 1.5)) + 1):
        z = z0 + i * 1.5
        hall.add(
            "%s_Post%d" % (bank, i),
            (*out_from(face, way, -1.2, -0.02), 0.5, 6.8, max(z0, z - 0.06), min(z1, z + 0.06)),
            shade(LOCKER, 0.55), "Metal",
        )  # fmt: skip
    labels = []
    for i in range(int(round((z1 - z0) / 1.5))):
        # Numbers rise from the viewer's left to right.
        zc = z1 - 0.75 - i * 1.5 if way > 0 else z0 + 0.75 + i * 1.5
        n = first + i
        colour = shade(LOCKER, DOOR_SHADE * rng.uniform(0.78, 1.18))
        swing = OPEN.get(n, 0)
        dent = n in DENTED
        # A door hinges on the viewer's left.
        hinge = (face - way * 0.12, 3.65, zc + 0.68 * way)

        def piece(name, near, far, y0, y1, za, zb, piece_colour, material="Metal"):
            full = "%s_%d_%s" % (bank, n, name)
            if swing:
                full = "Clutter_" + full
            entry = hall.add(full, (*out_from(face, way, near, far), y0, y1, za, zb), piece_colour, material)  # fmt: skip
            if swing:
                turn(entry, "y", swing, hinge)
            return entry

        if dent:
            piece("Door", -0.18, -0.1, DENT_HEIGHT, 6.75, zc - 0.66, zc + 0.66, colour)
            # The foot of the door is stove in, which leaves a bright crease and dark edges.
            foot = piece("Foot", -0.18, -0.1, 0.55, DENT_HEIGHT, zc - 0.66, zc + 0.66, shade(colour, 0.7))  # fmt: skip
            turn(foot, "z", -way * DENT_DEGREES, (face - way * 0.1, DENT_HEIGHT, zc))
            piece("Crease", -0.1, -0.085, DENT_HEIGHT - 0.04, DENT_HEIGHT + 0.03, zc - 0.62, zc + 0.5, shade(colour, 1.7))  # fmt: skip
        else:
            piece("Door", -0.18, -0.1, 0.55, 6.75, zc - 0.66, zc + 0.66, colour)
        for v, y in enumerate((5.95, 6.17, 6.39), 1):
            piece("Vent%d" % v, -0.1, -0.085, y - 0.045, y + 0.045, zc - 0.42, zc + 0.42, LOCKER_INSIDE, "SmoothPlastic")  # fmt: skip
        hz = zc - 0.46 * way
        piece("Handle", -0.1, 0.02, 3.25, 3.85, hz - 0.07, hz + 0.07, shade(METAL, rng.uniform(0.8, 1.2)))  # fmt: skip
        piece("Plate", -0.1, -0.05, 4.82, 5.72, zc - 0.65, zc + 0.65, PLATE)
        text = label(
            str(n), NUMBER_PAINT,
            Position={"UDim2": [[round((i * 1.5 + 0.1) / (z1 - z0), 6), 0], [0, 0]]},
            Size={"UDim2": [[round(1.3 / (z1 - z0), 6), 0], [1, 0]]},
            TextSize=NUMBER_SIZE,
        )  # fmt: skip
        if swing:
            # An open door takes its number with it, on its own strip.
            strip = piece("Number", -0.04, -0.035, 4.77, 5.77, zc - 0.65, zc + 0.65, None, "SmoothPlastic")  # fmt: skip
            strip["properties"]["Transparency"] = 1
            text["properties"]["Position"] = {"UDim2": [[0, 0], [0, 0]]}
            text["properties"]["Size"] = {"UDim2": [[1, 0], [1, 0]]}
            lettering(strip, "Right" if way > 0 else "Left", [text])
        else:
            labels.append(text)
    # One clear strip carries the numbers of every shut door in the bank.
    strip = hall.add(
        bank + "_Numbers", (*out_from(face, way, -0.04, -0.035), 4.77, 5.77, z0, z1), None,
        Transparency=1,
    )  # fmt: skip
    lettering(strip, "Right" if way > 0 else "Left", labels)


def cell(column, row):
    """The middle of a ceiling cell."""
    return (-8 + column * 4, -2 - row * 4)


def floor(hall, rng):
    for i in range(10):
        for k in range(20):
            x0, z0 = -10 + i * 2, -40 + k * 2
            colour = shade(TILE, rng.uniform(*TILE_SHADES))
            roll = rng.random()
            box = (x0 + 0.025, x0 + 1.975, 0, 0.02, z0 + 0.025, z0 + 1.975)
            name = "Tile_%d_%d" % (i, k)
            if roll < 0.025:
                continue  # gone: the dark subfloor shows
            if roll < 0.1:
                # A corner broken off.
                cut_x, cut_z = rng.uniform(0.5, 1.3), rng.uniform(0.4, 1.2)
                hall.add(name + "a", (box[0], box[1], 0, 0.02, box[4] + cut_z, box[5]), colour, "Concrete", Reflectance=TILE_REFLECTANCE)  # fmt: skip
                hall.add(name + "b", (box[0] + cut_x, box[1], 0, 0.02, box[4], box[4] + cut_z), colour, "Concrete", Reflectance=TILE_REFLECTANCE)  # fmt: skip
            else:
                hall.add(name, box, colour, "Concrete", Reflectance=TILE_REFLECTANCE)
    # What is left of the floor stripes.
    for side, x in (("West", -7.5), ("East", 7.5)):
        z, n = -39.5, 0
        while z < -1:
            length = rng.uniform(1.2, 5)
            hall.add("Stripe%s%d" % (side, n), (x - 0.4, x + 0.4, 0.033, 0.037, z, min(z + length, -0.5)), shade(BAND, 0.9), Transparency=0.72)  # fmt: skip
            z += length + rng.uniform(0.4, 2.6)
            n += 1


def ceiling(hall, rng):
    for x in (-6, -2, 2, 6):
        hall.add("Clutter_GridAlong%d" % x, (x - 0.07, x + 0.07, GRID_Y, GRID_Y + 0.14, -40, 0), GRID, "Metal")  # fmt: skip
    for k in range(1, 10):
        z = -k * 4
        hall.add("Clutter_GridAcross%d" % k, (-10, 10, GRID_Y + 0.02, GRID_Y + 0.12, z - 0.07, z + 0.07), GRID, "Metal")  # fmt: skip
    for column in range(5):
        for row in range(10):
            here = (column, row)
            x, z = cell(*here)
            if here in LAMPS:
                fixture(hall, "Clutter_Lamp%d_" % row, x, GRID_Y, z, *LAMPS[here])
                continue
            if here in MISSING_TILES:
                continue
            colour = shade(CEILING, rng.uniform(*CEILING_SHADES))
            box = (x - 1.92, x + 1.92, GRID_Y + 0.12, GRID_Y + 0.24, z - 1.92, z + 1.92)
            tile = hall.add("Clutter_Ceiling_%d_%d" % here, box, colour, "Plaster")
            if here in SAGGING_TILES:
                degrees = SAGGING_TILES[here]
                turn(tile, "z", degrees, (x - math.copysign(1.92, degrees), GRID_Y + 0.12, z))
            elif here == HANGING_TILE:
                turn(tile, "x", 38, (x, GRID_Y + 0.12, z - 1.92))
    # A metal angle where the grid meets the walls.
    for n, x in enumerate((-9.93, 9.93), 1):
        hall.add("Clutter_GridEdgeSide%d" % n, (x - 0.07, x + 0.07, GRID_Y - 0.02, GRID_Y + 0.1, -40, 0), GRID, "Metal")  # fmt: skip
    for n, z in enumerate((-39.93, -0.07), 1):
        hall.add("Clutter_GridEdgeEnd%d" % n, (-9.86, 9.86, GRID_Y - 0.02, GRID_Y + 0.1, z - 0.07, z + 0.07), GRID, "Metal")  # fmt: skip
    # Pipes in the dark above the grid, seen through the gaps.
    for n, (x, radius) in enumerate(((-3.4, 0.22), (-2.7, 0.14), (7.2, 0.2)), 1):
        hall.disc("Clutter_Pipe%d" % n, (x, 13.75, -20), radius, 40, "z", PIPE, "CorrodedMetal")  # fmt: skip
    # Loose wires under two of the gaps.
    for n, (column, row) in enumerate((MISSING_TILES[0], MISSING_TILES[5]), 1):
        x, z = cell(column, row)
        for w, (dx, drop, lean) in enumerate(((-0.4, 2.1, 12), (0.3, 1.4, -18)), 1):
            wire = hall.add("Clutter_Wire%d_%d" % (n, w), (x + dx - 0.025, x + dx + 0.025, 13.8 - drop, 13.8, z - 0.025, z + 0.025), (14, 14, 14))  # fmt: skip
            turn(wire, "z", lean, (x + dx, 13.8, z))


def walls(hall, rng):
    # The old paint band.
    runs = {-10: [(-4, 0), (-24, -23.4), (-16.6, -16), (-40, -36)], 10: [(-2.65, 0), (-16.75, -13.35), (-26, -25.25), (-40, -38)]}  # fmt: skip
    for face, way in ((-10, 1), (10, -1)):
        side = "West" if way > 0 else "East"
        for n, (z0, z1) in enumerate(runs[face], 1):
            hall.add("Band%s%d" % (side, n), (*out_from(face, way, 0, 0.03), 3.5, 5.5, z0, z1), BAND, "Plaster")  # fmt: skip
    for n, (z0, z1) in enumerate(((-39.97, -39.94), (-0.06, -0.03)), 1):
        hall.add("BandEnd%d" % n, (-9.9, 9.9, 3.5, 5.5, z0, z1), BAND, "Plaster")
    # Skirting.
    for face, way, runs_ in ((-10, 1, [(-4, 0), (-24, -16), (-40, -36)]), (10, -1, [(-3, 0), (-26, -13), (-40, -38)])):  # fmt: skip
        for n, (z0, z1) in enumerate(runs_, 1):
            hall.add("Skirt%d_%d" % (way > 0, n), (*out_from(face, way, 0, 0.09), 0, 0.6, z0, z1), WOOD, "Wood")  # fmt: skip
    hall.add("SkirtNorth", (-9.9, 9.9, 0, 0.6, -40, -39.91), WOOD, "Wood")
    hall.add("SkirtSouth", (-9.9, 9.9, 0, 0.6, -0.09, 0), WOOD, "Wood")
    # Door and window frames.
    for n, (z0, z1) in enumerate(((-13.35, -13), (-3, -2.65)), 1):
        hall.add("Jamb%d" % n, (9.9, 10, 0.6, 10, z0, z1), WOOD, "Wood")
    hall.add("DoorHead", (9.9, 10, 10, 10.35, -13.35, -2.65), WOOD, "Wood")
    for n, (y0, y1, z0, z1) in enumerate((
        (3.25, 3.5, -25.25, -16.75), (7.5, 7.75, -25.25, -16.75),
        (3.5, 7.5, -25.25, -25), (3.5, 7.5, -17, -16.75),
    ), 1):  # fmt: skip
        hall.add("WindowFrame%d" % n, (9.9, 10, y0, y1, z0, z1), WOOD, "Wood")
    hall.add("WindowBar", (10.7, 10.8, 3.5, 7.5, -21.08, -20.92), WOOD, "Wood")
    # The classroom door, standing open inside the alcove.
    door = hall.add("Clutter_Door", (10.3, 13.3, 0.05, 9.6, -13.2, -13.02), shade(WOOD, 0.85), "Wood")  # fmt: skip
    turn(door, "y", -14, (10.3, 0, -13.1))

    # Conduit and a junction box along the top of the west wall.
    hall.disc("Clutter_Conduit1", (-9.82, 11.4, -20), 0.14, 40, "z", PIPE, "CorrodedMetal")  # fmt: skip
    hall.disc("Clutter_Conduit2", (-9.88, 10.85, -20), 0.08, 40, "z", shade(METAL, 0.6), "Metal")
    hall.add("Clutter_Junction", (-10, -9.6, 10.7, 11.75, -21, -19.8), shade(METAL, 0.7), "Metal")
    for n, z in enumerate(range(-36, -2, 6), 1):
        hall.add("Clutter_Clip%d" % n, (-10, -9.68, 11.2, 11.6, z - 0.08, z + 0.08), METAL, "Metal")


def grime(hall, rng):
    # The side walls above the lockers, doorway and window. Openings: (from, to, their top).
    door, window = (-13, -3, 10.35), (-25, -17, 7.75)
    for side, face, at, openings in (
        ("West", "Right", -9.97, ()),
        ("East", "Left", 9.97, (door, window)),
    ):
        panel = Grime(hall, "Grime%sHigh" % side, face, at, -40, 0, WATER_LOWEST, GRID_Y)
        edges = sorted({-40, 0, *(z for a, b, _ in openings for z in (a, b))})
        for a, b in zip(edges, edges[1:]):
            floor_ = next((top for lo, hi, top in openings if lo <= a and b <= hi), 0)
            panel.top_shade(a, b, floor_)
        for z in (-1.8, -6.5, -11, -16, -21, -27.5, -32, -38):
            floor_ = next((top for lo, hi, top in openings if lo - 0.8 < z < hi + 0.8), 0)
            panel.streaks(rng, z, floor_, WATER if rng.random() < 0.6 else DIRT)
    # The feet of the walls, one panel to each unbroken stretch, so that no seam shows.
    height, see = FOOT_SHADE
    for side, face, at, runs in (
        ("West", "Right", -9.97, ((-4, 0), (-24, -16), (-40, -36))),
        ("East", "Left", 9.97, ((-3, 0), (-26, -13), (-40, -38))),
    ):
        for n, (a, b) in enumerate(runs, 1):
            Grime(hall, "Grime%sFoot%d" % (side, n), face, at, a, b, 0, height).mark(a, b, 0, height, DIRT, 1, see)  # fmt: skip
    # The end walls, and the back of the room behind the doorway.
    for name, face, at, clusters in (
        ("North", "Back", -39.95, (-8, -4.5, -1, 3, 6.5, 9)),
        ("South", "Front", -0.05, (-6, 1, 7)),
    ):
        panel = Grime(hall, "Grime" + name, face, at, -10, 10, 0, GRID_Y)
        panel.top_shade(-10, 10, 0)
        panel.mark(-10, 10, 0, height, DIRT, 1, see + 0.15)
        for x in clusters:
            panel.streaks(rng, x, 0, WATER)
    back = Grime(hall, "GrimeAlcove", "Left", 13.97, -13, -3, 0, 14)
    back.mark(-13, -3, 8, 14, DIRT, 0.3, 1)
    back.mark(-13, -3, 0, height, DIRT, 1, see)

    # Rust creeping up the lockers and running from the vents. Nothing crosses an open door.
    for bank, (face, way, z0, z1, first) in BANKS.items():
        panel = Grime(hall, bank + "_Rust", "Right" if way > 0 else "Left", face - way * 0.08, z0, z1, 0.5, 6.75)  # fmt: skip
        gaps = []
        for n in OPEN:
            i = n - first
            if 0 <= i < 8:
                zc = z1 - 0.75 - i * 1.5 if way > 0 else z0 + 0.75 + i * 1.5
                gaps.append((zc - 0.75, zc + 0.75))
        edges = [z0, *(z for gap in sorted(gaps) for z in gap), z1]
        shut = [(a, b) for a, b in zip(edges[::2], edges[1::2]) if b - a > 0.1]
        for a, b in shut:
            panel.mark(a, b, 0.5, 3.6, DIRT, 1, 0.25)
            panel.mark(a, b, 0.5, 1.4, RUST, 1, 0.3)

        def along(wide):
            a, b = rng.choices(shut, weights=[b - a for a, b in shut])[0]
            return rng.uniform(a, b - wide)

        for _ in range(RUST_DRIPS):
            wide = rng.uniform(2, 6) / GRIME_PPS
            a = along(wide)
            panel.mark(a, a + wide, 0.5, 0.5 + rng.uniform(0.4, 1.8), RUST, 1, rng.uniform(0.2, 0.5))
        for _ in range(VENT_DRIPS):
            wide = rng.uniform(1, 2.5) / GRIME_PPS
            a = along(wide)
            panel.mark(a, a + wide, 5.85 - rng.uniform(0.5, 2.2), 5.85, RUST, rng.uniform(0.45, 0.7), 1)


def props(hall, rng):
    # A noticeboard hanging by one corner, with what is left on it.
    pivot = (9.9, 6.6, -13.7)
    board = [hall.add("Board", (9.93, 9.97, 4.3, 6.7, -16.7, -13.6), (108, 82, 54), "Cardboard")]
    for n, (y, z, h, w) in enumerate(((5.8, -16, 0.9, 0.7), (5.1, -15, 0.7, 0.9), (6, -14.3, 0.6, 0.5)), 1):  # fmt: skip
        board.append(hall.add("Notice%d" % n, (9.91, 9.93, y - h / 2, y + h / 2, z - w / 2, z + w / 2), shade(PAPER, rng.uniform(0.7, 1))))  # fmt: skip
    for entry in board:
        turn(entry, "x", -13, pivot)

    # A small faded crest and the room number.
    crest = hall.add("Crest", (-1.1, 1.1, 8.2, 10.2, -40, -39.95), shade(BAND, 0.8), "Plaster")
    lettering(crest, "Back", [label("THMS", PAINT, TextScaled=True)])
    sign = hall.add("RoomSign", (9.95, 10, 10.6, 11.7, -9.6, -6.4), SIGN)
    lettering(sign, "Left", [label("ROOM 12", PAINT, TextSize=TEXT_SIZE)])
    # A task item's stand-in, stuck to the worn lockers where the reading spot looks.
    card = hall.add("Card", (-9.97, -9.94, 2.0, 3.3, -32.6, -27.4), SIGN)
    lettering(card, "Right", [label("SAMPLE ITEM", PAINT, TextSize=TEXT_SIZE)])

    # A sample slide gap marker.
    a, b = MARKER_Z
    for n, z in enumerate((a, b), 1):
        hall.add("Marker%d" % n, (-10, -9.95, 0.6, 4, z - 0.15, z + 0.15), MARKER)
        hall.add("MarkerEdge%d" % n, (-10, -9.96, 0.6, 4.25, z - 0.4, z - 0.15), MARKER_EDGE)
        hall.add("MarkerFar%d" % n, (-10, -9.96, 0.6, 4.25, z + 0.15, z + 0.4), MARKER_EDGE)
    hall.add("MarkerTop", (-10, -9.95, 4, 4.2, a - 0.15, b + 0.15), MARKER)

    # A chair on its back under the window.
    at = (7.6, 0, -20.5)
    x, _, z = at
    seat = (48, 70, 70)
    chair = [hall.add("Clutter_ChairSeat", (x - 0.8, x + 0.8, 1.5, 1.7, z - 0.8, z + 0.8), seat)]
    chair.append(hall.add("Clutter_ChairBack", (x - 0.8, x + 0.8, 2.2, 3.4, z + 0.66, z + 0.82), seat))  # fmt: skip
    for n, (dx, dz) in enumerate(((-0.7, -0.7), (0.7, -0.7), (-0.7, 0.7), (0.7, 0.7)), 1):
        top = 3.3 if dz > 0 else 1.5
        chair.append(hall.add("Clutter_ChairLeg%d" % n, (x + dx - 0.07, x + dx + 0.07, 0, top, z + dz - 0.07, z + dz + 0.07), METAL, "Metal"))  # fmt: skip
    for entry in chair:
        turn(entry, "x", 90, (x, 0.82, z))
        turn(entry, "y", 34, at)

    # Papers, and ceiling tiles that have come down.
    for n in range(26):
        side = -1 if n % 3 else 1
        x, z = side * rng.uniform(3.6, 9), rng.uniform(-37, -3)
        sheet = hall.add("Paper%d" % n, (x - 0.33, x + 0.33, 0.038 + n * 0.0004, 0.042 + n * 0.0004, z - 0.45, z + 0.45), shade(PAPER, rng.uniform(0.7, 1)))  # fmt: skip
        turn(sheet, "y", rng.uniform(0, 180), (x, 0, z))
    for n, (x, z, w, d, yaw, tilt) in enumerate((
        (-7.5, -10.5, 2.6, 2.1, 25, 5), (-6.9, -20.3, 1.3, 1, 70, 0), (7.8, -34, 3.2, 2.4, -15, 8),
        (6.4, -5.5, 1.4, 1.7, 50, 3), (-7.6, -38, 2, 1.2, 10, 0),
    ), 1):  # fmt: skip
        slab = hall.add("Clutter_Fallen%d" % n, (x - w / 2, x + w / 2, 0.05, 0.17, z - d / 2, z + d / 2), FALLEN, "Plaster")  # fmt: skip
        turn(slab, "z", tilt, (x, 0.05, z))
        turn(slab, "y", yaw, (x, 0.05, z))


def kit_hall():
    hall = Hall("Kit_")
    for name, (box, role) in SHELL.items():
        if role == "floor":
            hall.add(name, box, SUBFLOOR, "Concrete", solid=True)
        elif role == "wall":
            hall.add(name, box, WALL, "Plaster", solid=True)
        elif role == "alcove":
            hall.add(name, box, ALCOVE_WALL, "Plaster", solid=True)
        elif role == "void":
            hall.add(name, box, VOID, solid=True, CastShadow=False)
        elif role == "bank":
            # Unseen, so that the recessed lockers can be built inside the same collision.
            hall.add(name, box, LOCKER_INSIDE, solid=True, Transparency=1, CastShadow=False)
        elif role == "pane":
            hall.add(name, box, (60, 70, 68), "Glass", solid=True, Transparency=0.6, CastShadow=False)  # fmt: skip
        else:
            hall.add(name, box, (10, 13, 20), solid=True)
    # Each feature has its own seed, so that changing one doesn't reshuffle the others.
    for bank, spec in BANKS.items():
        lockers(hall, random.Random("lockers " + bank), bank, *spec)
    floor(hall, random.Random("floor"))
    ceiling(hall, random.Random("ceiling"))
    walls(hall, random.Random("walls"))
    grime(hall, random.Random("grime"))
    props(hall, random.Random("props"))
    return hall.parts


def grey_hall():
    hall = Hall("Grey_", GREY_X)
    teal = (24, 92, 92)
    flat = {
        "floor": (99, 95, 98), "wall": (180, 180, 175), "alcove": (180, 180, 175), "void": (95, 95, 100),
        "bank": teal, "pane": (200, 215, 220), "night": (180, 180, 175),
    }  # fmt: skip
    for name, (box, role) in SHELL.items():
        extra = {"Transparency": 0.6} if role == "pane" else {}
        if role == "void":
            extra["CastShadow"] = False
        hall.add(name, box, flat[role], "Plastic", solid=True, **extra)
    runs = {1: ((-4, 0), (-24, -16), (-40, -36)), -1: ((-3, 0), (-17, -13), (-40, -38))}
    for face, way in ((-10, 1), (10, -1)):
        for n, (z0, z1) in enumerate(runs[way], 1):
            hall.add("Band%d_%d" % (way > 0, n), (*out_from(face, way, 0, 0.05), 3.5, 5.5, z0, z1), teal, "Plastic")  # fmt: skip
    return hall.parts


def spawn():
    hall = Hall("")
    hall.add(
        "Spawn", (-2, 2, 0.1, 0.2, -4, -1), None, class_name="SpawnLocation", Transparency=1,
        Neutral=True, Duration=0,
    )  # fmt: skip
    return hall.parts


def model_text(parts):
    lines = ",\n".join("    " + json.dumps(entry) for entry in parts)
    return '{\n  "className": "Folder",\n  "children": [\n%s\n  ]\n}\n' % lines


# ---------------------------------------------------------------------------
# Checks, on the JSON that Rojo will build.


def load(text):
    boxes = []
    for entry in json.loads(text)["children"]:
        box = Box("SchoolKit", entry)
        box.turned = any(abs(v) not in (0, 1) for v in entry["properties"]["CFrame"][3:])
        box.entry = entry
        boxes.append(box)
    return boxes


def children(box, class_name):
    for child in box.entry.get("children", []):
        if child["className"] == class_name:
            yield child["properties"]
        for grandchild in child.get("children", []):
            if grandchild["className"] == class_name:
                yield grandchild["properties"]


def luminance(colour):
    linear = [
        c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        for c in (channel / 255 for channel in colour)
    ]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


# The stretch of wall the slide gap marker is on.
MARKER_ZONE = Box(
    "Zone",
    part("Zone", (-10, -9, 0, 4.25, MARKER_Z[0] - 0.4, MARKER_Z[1] + 0.4)),
)


def check_hall(boxes, dx, fail):
    solid = [b for b in boxes if b.collides]
    for box in boxes:
        name = box.name
        if not name.startswith(PREFIX):
            fail("%s does not start with %s" % (name, PREFIX))
        if box.class_name == "MeshPart" or "MeshId" in box.props:
            fail("%s is a mesh" % name)
        if "Color" in box.props:
            r, g, _ = (round(c * 255) for c in box.props["Color"])
            if r > 40 and g < 0.6 * r:
                fail("%s is coloured too close to red" % name)
        if box.collides:
            continue
        if box.props.get("CanQuery", True) or box.props.get("CanTouch", True):
            fail("%s can be touched or queried" % name)
        if box.class_name == "SpawnLocation":
            continue
        for mark in children(box, "Frame"):
            r, g, _ = (round(c * 255) for c in mark["BackgroundColor3"])
            if r > 40 and g < 0.6 * r:
                fail("%s has a mark coloured too close to red" % name)
            if mark["BackgroundColor3"] == rgb(WATER):
                low = box.high[1] - (mark["Position"]["UDim2"][1][1] + mark["Size"]["UDim2"][1][1]) / GRIME_PPS
                if low < WATER_LOWEST - 0.1:
                    fail("%s has water low on a wall, where it could be misread" % name)
        flat = box.high[1] <= 0.1
        if "_Clutter_" in name:
            x0, x1 = box.low[0] - dx, box.high[0] - dx
            if not flat and box.low[1] < 8 and x0 < RUNNING_LINE and x1 > -RUNNING_LINE:
                fail("%s is in the running line" % name)
            if all(overlap(box, MARKER_ZONE, axis) > EPS for axis in range(3)):
                fail("%s covers the slide gap marker" % name)
            continue
        if flat:
            continue
        # Anything else is set into the shell, or stands no more than 0.1 proud of it. The wear
        # flakes are turned in the wall's plane, so their bounds are right across the wall.
        if not any(
            all(overlap(box, wall, o) > EPS for o in range(3) if o != axis)
            and box.low[axis] >= wall.low[axis] - 0.1 - 1e-3
            and box.high[axis] <= wall.high[axis] + 0.1 + 1e-3
            for wall in solid
            for axis in range(3)
        ):
            fail("%s stands more than 0.1 proud and is not marked as clutter" % name)

    # Two faces in one plane flicker. Turned and round parts are left to the eye.
    straight = [
        b for b in boxes
        if not b.turned and b.transparency < 1 and b.class_name == "Part" and "Shape" not in b.props
    ]  # fmt: skip
    for i, a in enumerate(straight):
        for b in straight[i + 1 :]:
            for axis in range(3):
                others = [o for o in range(3) if o != axis]
                if any(overlap(a, b, o) <= 1e-3 for o in others):
                    continue
                for side, other, way in ((a.low, b.low, -1), (a.high, b.high, 1)):
                    if abs(side[axis] - other[axis]) > 1e-4:
                        continue
                    point = [0.0, 0.0, 0.0]
                    for o in others:
                        point[o] = (max(a.low[o], b.low[o]) + min(a.high[o], b.high[o])) / 2
                    point[axis] = side[axis] + way * 0.001
                    if not any(
                        s is not a and s is not b
                        and all(s.low[n] - EPS <= point[n] <= s.high[n] + EPS for n in range(3))
                        for s in solid
                    ):  # fmt: skip
                        fail("%s and %s share a face" % (a.name, b.name))


def check(outputs):
    failures = []
    fail = failures.append
    halls = {name: load(text) for name, text in outputs.items()}
    kit_parts, grey_parts = halls["Kit"], halls["Grey"]
    check_hall(kit_parts, 0, fail)
    check_hall(grey_parts, GREY_X, fail)

    def colliding(boxes, dx):
        return sorted(
            (tuple(round(v - (dx if n == 0 else 0), 4) for n, v in enumerate(b.low)),
             tuple(round(v - (dx if n == 0 else 0), 4) for n, v in enumerate(b.high)))
            for b in boxes if b.collides
        )  # fmt: skip

    if colliding(kit_parts, 0) != colliding(grey_parts, GREY_X):
        fail("the two halls do not have identical colliding boxes")

    texts = [t["Text"] for b in kit_parts for t in children(b, "TextLabel")]
    if sorted(int(t) for t in texts if t.isdigit()) != list(range(101, 125)):
        fail("the lockers must be numbered 101 to 124, each once")

    lamps = [(b, light) for b in kit_parts for light in children(b, "SurfaceLight")]
    shadowed = sum(light["Shadows"] for _, light in lamps)
    flickering = sum(FLICKER_TAG in b.tags for b, _ in lamps)
    if len(lamps) > MAX_LIGHTS:
        fail("the hall has %d lights, more than %d" % (len(lamps), MAX_LIGHTS))
    if shadowed > MAX_SHADOW_LIGHTS:
        fail("%d lights cast shadows, more than %d" % (shadowed, MAX_SHADOW_LIGHTS))
    if flickering > 2:
        fail("%d lights flicker, more than 2" % flickering)
    # No stretch of the hall may be left to a flickering lamp alone, or to no lamp.
    steady = sorted(b.centre[2] for b, _ in lamps if FLICKER_TAG not in b.tags)
    gaps = [b - a for a, b in zip([-40] + steady, steady + [0])]
    if max(gaps) > MAX_LIGHT_GAP:
        fail("there is a stretch of %s studs with no steady lamp" % max(gaps))

    if len(kit_parts) > MAX_PARTS:
        fail("the hall has %d parts, more than %d" % (len(kit_parts), MAX_PARTS))
    frames = sum(len(list(children(b, "Frame"))) for b in kit_parts)
    if frames > MAX_FRAMES:
        fail("the hall has %d grime frames, more than %d" % (frames, MAX_FRAMES))
    if NUMBER_SIZE / PPS * DIGIT_RATIO < MIN_DIGIT:
        fail("locker digits are under %s studs tall" % MIN_DIGIT)
    if contrast(NUMBER_PAINT, PLATE) < MIN_CONTRAST or contrast(PAINT, SIGN) < MIN_CONTRAST:
        fail("lettering has too little contrast with its plate")
    if "rbxassetid" in "".join(outputs.values()):
        fail("the kit must use no uploaded or catalogue asset")
    counts = {"parts": len(kit_parts), "lights": len(lamps), "shadowed": shadowed,
              "flickering": flickering, "frames": frames}  # fmt: skip
    return sorted(set(failures)), counts


def generate():
    """Returns ({name: text}, failures, counts)."""
    outputs = {
        "Kit": model_text(kit_hall()),
        "Grey": model_text(grey_hall()),
        "Markers": model_text(spawn()),
    }
    failures, counts = check(outputs)
    return outputs, failures, counts


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    checking = bool(arguments)
    outputs, failures, counts = generate()
    expected = {MAP_DIR / (name + ".model.json"): text for name, text in outputs.items()}

    # Anything else in the folder would be built into the place without being checked.
    if MAP_DIR.is_dir():
        failures += [
            "%s was not generated by this script" % path.relative_to(ROOT)
            for path in sorted(MAP_DIR.iterdir())
            if path not in expected and path.name != ".DS_Store"
        ]
    if checking:
        failures += [
            "%s is stale: run python3 tools/kit/build_hallway.py" % path.relative_to(ROOT)
            for path, text in expected.items()
            if not path.is_file() or path.read_bytes() != text.encode("utf-8")
        ]
    if failures:
        for failure in failures[:40]:
            print("FAIL: %s" % failure, file=sys.stderr)
        return 1
    if not checking:
        for path, text in expected.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text.encode("utf-8"))
    print(
        "All hallway checks passed%s: %d parts, %d lamps (%d flicker), %d casting shadows, %d grime frames."
        % ("" if checking else " and written", counts["parts"], counts["lights"],
           counts["flickering"], counts["shadowed"], counts["frames"])
    )  # fmt: skip
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
