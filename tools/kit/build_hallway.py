#!/usr/bin/env python3
"""Generates the test hallway, its greybox twin, the swatches and the material variants.

Usage: python3 tools/kit/build_hallway.py          check, then write tests/school-kit/map and kit/materials
       python3 tools/kit/build_hallway.py --check  check, and fail if the committed files are stale

Coordinates are studs: X east, Z south (north is -Z). Boxes are (x0, x1, y0, y1, z0, z1). The floor
is y = 0. Edit the layout below and run this again; never edit the output by hand.
"""

import json
import math
import re
import sys

sys.dont_write_bytecode = True

import kit  # noqa: E402

sys.path.insert(0, str(kit.ROOT / "tools" / "map"))

from build_map import EPS, ROOT, Box, number, overlap, part  # noqa: E402

MAP_DIR = ROOT / "tests" / "school-kit" / "map"
PREFIX = "SchoolKit_"

# ---------------------------------------------------------------------------
# Layout

GREY_X = 400  # the greybox twin stands this far east
SWATCH_X = -200

# The colliding shell, the same in both halls. name: (box, role)
SHELL = {
    "Floor": ((-10, 10, -1, 0, -40, 0), "floor"),
    "Ceiling": ((-12, 12, 14, 15, -42, 2), "ceiling"),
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
    "AlcoveBack": ((14, 16, 0, 14, -15, -1), "wall"),
    "AlcoveNorth": ((12, 14, 0, 14, -15, -13), "wall"),
    "AlcoveSouth": ((12, 14, 0, 14, -3, -1), "wall"),
    "AlcoveCeiling": ((12, 16, 14, 15, -15, -1), "ceiling"),
    "WindowPane": ((10.8, 11.2, 3.5, 7.5, -25, -17), "pane"),
    "WindowBack": ((12, 12.5, 3, 8, -25.5, -16.5), "dark"),
}

# name: (x of the wall face, way out of the wall, z from, z to, first number, finish)
BANKS = {
    "Bank1": (-10, 1, -16, -4, 101, "clean"),
    "Bank2": (-10, 1, -36, -24, 109, "worn"),
    "Bank3": (10, -1, -38, -26, 117, "clean"),
}
DENTED = 113
DENT_TURN = math.radians(1)

# Where the teal band and the base trim run on each side wall, as (z from, z to).
BAND = {-10: [(-4, 0), (-24, -16), (-40, -36)], 10: [(-3, 0), (-17, -13), (-26, -25), (-40, -38)]}
TRIM = {-10: BAND[-10], 10: [(-3, 0), (-26, -13), (-40, -38)]}

LINE_WIDTH = 0.06
LIGHTS = [(-8, -4), (-20, -16), (-32, -28)]
STAIN_AT = (4, -14)  # the middle of the ceiling tile x 2..6, z -16..-12
STAIN_DISCS = ((0, 0, 1.6, 0.02), (0.7, 0.4, 1.1, 0.025), (-0.6, -0.6, 0.9, 0.03))
# Triangular flakes above bank 3: (z, y, long side, tall side, turn in degrees)
FLAKES = (
    (-31.0, 12.4, 1.5, 1.2, 10),
    (-32.8, 11.6, 1.2, 1.4, 75),
    (-34.4, 12.8, 0.9, 0.7, 140),
    (-32.6, 13.2, 0.7, 0.5, 205),
    (-34.6, 11.2, 0.8, 0.6, 300),
)

# Swatches: clean and worn side by side, one pair for each surface.
SWATCH_PITCH = 20
SWATCH_VIEW = 15  # studs from a worn panel's face to the standing mark

PLATE = (1.3, 0.85)  # wide, tall
PLATE_Y = 5.3
PPS = 80  # pixels per stud on the lettering
TEXT_SIZE = 80  # so a line of text is 1 stud high
# The digit height of Source Sans Pro Bold as a share of its line height, read from the font file.
DIGIT_RATIO = 647 / 1257
MIN_DIGIT = 0.5
MIN_CONTRAST = 4.5

# The map's flat colours, for the greybox.
GREY_FLOOR = (99, 95, 98)
GREY_WALL = (180, 180, 175)
GREY_CEILING = (95, 95, 100)
PANE_COLOUR = (200, 215, 220)
DARK_PANEL = (40, 46, 52)

# ---------------------------------------------------------------------------
# Parts


def rgb(colour):
    return [round(c / 255, 6) for c in colour]


def darker(colour, factor):
    return tuple(round(c * factor) for c in colour)


class Hall:
    def __init__(self, ids, prefix, dx=0):
        self.ids, self.prefix, self.dx = ids, prefix, dx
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

    def surface(self, name, box, key, finish, colour=None, **properties):
        """A part of one of the kit's surfaces: textured when its ids exist, built-in if not."""
        surface = kit.SURFACES[key]
        colour = colour or surface[finish]
        if kit.variant_ids(self.ids, key, finish):
            properties["MaterialVariant"] = kit.variant_name(key, finish)
            colour = kit.part_colour(key, colour) if surface["tinted"] else (255, 255, 255)
        return self.add(name, box, colour, surface["material"], **properties)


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


def lettering(entry, face, labels):
    entry["children"] = [
        {
            "name": "Lettering",
            "className": "SurfaceGui",
            "properties": {"Face": face, "SizingMode": "PixelsPerStud", "PixelsPerStud": PPS},
            "children": labels,
        }
    ]


def decal(hall, name, box, face, quarter):
    """A clear holder carrying one quarter of the decal sheet."""
    entry = hall.add(name, box, None, Transparency=1)
    column, row = kit.DECALS[quarter]
    entry["children"] = [
        {
            "name": "Decal",
            "className": "Decal",
            "properties": {
                "Face": face,
                "ColorMapContent": "rbxassetid://%d" % hall.ids["decals"],
                "UVScale": [0.5, 0.5],
                "UVOffset": [column * 0.5, row * 0.5],
            },
        }
    ]


def out_from(face, way, depth):
    """The x range that stands depth proud of a wall face."""
    return (face, face + depth) if way > 0 else (face - depth, face)


def lockers(hall, bank, face, way, z0, z1, first, finish):
    base = kit.SURFACES["locker"][finish]
    plate_colour = kit.WORN_PLATE if finish == "worn" else kit.CREAM
    dent_finish = darker(base, 0.72)

    hall.surface(
        bank + "_Kick", (*out_from(face, way, 0.04), 0, 0.5, z0, z1), "locker", finish,
        darker(base, 0.55),
    )  # fmt: skip
    labels = []
    for i in range(int(round((z1 - z0) / 1.5))):
        # Numbers rise from the viewer's left to right.
        zc = z1 - 0.75 - i * 1.5 if way > 0 else z0 + 0.75 + i * 1.5
        number_ = first + i
        dented = number_ == DENTED
        turn = DENT_TURN if dented else 0

        def piece(name, depth, y0, y1, za, zb, colour, textured=False):
            """A detail of this door, turned with it about the door's middle if it is dented."""
            box = (*out_from(face, way, depth), y0, y1, za, zb)
            full = "%s_%d_%s" % (bank, number_, name)
            if textured:
                entry = hall.surface(full, box, "locker", finish, colour)
            else:
                entry = hall.add(full, box, colour)
            if turn:
                frame = entry["properties"]["CFrame"]
                dy, dz = frame[1] - 3.65, frame[2] - zc
                cos, sin = math.cos(turn), math.sin(turn)
                frame[1] = number(3.65 + cos * dy - sin * dz)
                frame[2] = number(zc + sin * dy + cos * dz)
                frame[3:] = [1, 0, 0, 0, round(cos, 6), round(-sin, 6), 0, round(sin, 6), round(cos, 6)]
            return entry

        half = 0.625 if dented else 0.7
        piece("Door", 0.05, 0.5, 6.8, zc - half, zc + half, base, textured=True)
        for n, y in enumerate((6.1, 6.3, 6.5), 1):
            piece("Slat%d" % n, 0.07, y - 0.04, y + 0.04, zc - 0.45, zc + 0.45, kit.INK)
        # The handle is 0.5 to the viewer's right of the middle.
        hz = zc - 0.5 * way
        piece("Handle", 0.1, 3.3, 3.9, hz - 0.075, hz + 0.075, (196, 200, 200))
        piece("Plate", 0.08, PLATE_Y - PLATE[1] / 2, PLATE_Y + PLATE[1] / 2,
              zc - PLATE[0] / 2, zc + PLATE[0] / 2, plate_colour)  # fmt: skip
        if dented:
            piece("Dent", 0.06, 1.6, 2.8, zc - 0.45, zc + 0.45, dent_finish)
        left = i * 1.5 + 0.75 - PLATE[0] / 2
        extra = {"Rotation": -1} if dented else {}
        labels.append(
            label(
                str(number_),
                kit.INK,
                Position={"UDim2": [[round(left / (z1 - z0), 6), 0], [0, 0]]},
                Size={"UDim2": [[round(PLATE[0] / (z1 - z0), 6), 0], [1, 0]]},
                TextSize=TEXT_SIZE,
                **extra,
            )
        )
    # One clear strip carries every number in the bank.
    near, far = sorted((face + way * 0.09, face + way * 0.095))
    strip = hall.add(
        bank + "_Numbers", (near, far, PLATE_Y - 0.5, PLATE_Y + 0.5, z0, z1), None, Transparency=1
    )
    lettering(strip, "Right" if way > 0 else "Left", labels)


def bands(hall, name, runs, y0, y1, colour, material):
    for face, way in ((-10, 1), (10, -1)):
        for n, (z0, z1) in enumerate(runs[face], 1):
            side = "West" if way > 0 else "East"
            hall.add("%s%s%d" % (name, side, n), (*out_from(face, way, 0.05), y0, y1, z0, z1), colour, material)  # fmt: skip
    # The end walls stop short of the side walls' pieces.
    hall.add(name + "North", (-9.95, 9.95, y0, y1, -40, -39.95), colour, material)
    hall.add(name + "South", (-9.95, 9.95, y0, y1, -0.05, 0), colour, material)


def kit_hall(ids):
    hall = Hall(ids, "Kit_")
    for name, (box, role) in SHELL.items():
        if role == "floor":
            hall.surface(name, box, "vct", "clean", solid=True)
        elif role == "wall":
            hall.surface(name, box, "wall", "clean", solid=True)
        elif role == "ceiling":
            hall.surface(name, box, "ceiling", "clean", solid=True, CastShadow=False)
        elif role == "bank":
            finish = BANKS[name][5]
            hall.surface(name, box, "locker", finish, darker(kit.SURFACES["locker"][finish], 0.7), solid=True)  # fmt: skip
        elif role == "pane":
            hall.add(name, box, PANE_COLOUR, solid=True, Transparency=0.6)
        else:
            hall.add(name, box, DARK_PANEL, solid=True)

    for bank, spec in BANKS.items():
        lockers(hall, bank, *spec)

    # Floor: the textured floor draws its own joints.
    if not kit.variant_ids(ids, "vct", "clean"):
        joint = darker(kit.SURFACES["vct"]["clean"], 0.8)
        half = LINE_WIDTH / 2
        for x in range(-8, 9, 2):
            hall.add("LineAlong%d" % x, (x - half, x + half, 0, 0.03, -40, 0), joint)
        for z in range(-38, -1, 2):
            hall.add("LineAcross%d" % -z, (-10, 10, 0, 0.025, z - half, z + half), joint)
    for name, x in (("StripeWest", -8), ("StripeEast", 7)):
        hall.add(name, (x, x + 1, 0, 0.05, -40, 0), kit.TEAL)

    bar = (150, 148, 138)
    for x in (-6, -2, 2, 6):
        hall.add("BarAlong%d" % x, (x - 0.06, x + 0.06, 13.94, 14, -40, 0), bar)
    for z in range(-36, -3, 4):
        hall.add("BarAcross%d" % -z, (-10, 10, 13.95, 14, z - 0.06, z + 0.06), bar)
    for n, (z0, z1) in enumerate(LIGHTS, 1):
        hall.add("Light%d" % n, (-2, 2, 13.98, 14, z0, z1), kit.CREAM)

    bands(hall, "Band", BAND, 3.5, 5.5, kit.TEAL, "SmoothPlastic")
    bands(hall, "Trim", TRIM, 0, 0.5, kit.RUBBER, "Rubber")

    sign = hall.add("RoomSign", (9.95, 10, 10.3, 11.7, -10.5, -5.5), kit.CREAM)
    lettering(sign, "Left", [label("ROOM 12", kit.INK, TextScaled=True)])
    banner = hall.add("Banner", (-5, 5, 8.5, 12.5, -40, -39.95), kit.TEAL)
    words = "%s\nHOME OF THE %s" % (kit.SCHOOL_NAME.upper(), kit.MASCOT.upper())
    lettering(banner, "Back", [label(words, kit.CREAM, TextScaled=True)])

    # Sign of neglect 1: a stained ceiling tile.
    x, z = STAIN_AT
    if ids["decals"]:
        decal(hall, "Wear1_Stain", (x - 1.8, x + 1.8, 13.975, 14, z - 1.8, z + 1.8), "Bottom", "stain")
    else:
        for n, (ox, oz, radius, depth) in enumerate(STAIN_DISCS, 1):
            box = (x + ox - radius, x + ox + radius, 14 - depth, 14, z + oz - radius, z + oz + radius)
            colour = kit.STAIN if n != 2 else darker(kit.STAIN, 0.95)
            entry = hall.add("Wear1_Stain%d" % n, box, colour, Shape="Cylinder")
            # A cylinder's round faces are on its X axis, so stand that upright.
            entry["properties"]["Size"] = [depth, 2 * radius, 2 * radius]
            entry["properties"]["CFrame"][3:] = [0, -1, 0, 1, 0, 0, 0, 0, 1]
    # Sign of neglect 2: peeling paint above the lockers on the east wall.
    for n, (z, y, long, tall, degrees) in enumerate(FLAKES, 1):
        entry = hall.add(
            "Wear2_Flake%d" % n, (9.97, 10, y - tall / 2, y + tall / 2, z - long / 2, z + long / 2),
            kit.PALE_PLASTER, "Plaster", class_name="Part",
        )  # fmt: skip
        entry["className"] = "WedgePart"
        cos, sin = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
        entry["properties"]["CFrame"][3:] = [1, 0, 0, 0, round(cos, 6), round(-sin, 6), 0, round(sin, 6), round(cos, 6)]  # fmt: skip
    # Sign of neglect 3 is bank 2 and its dented locker, built above.
    if ids["decals"]:
        decal(hall, "Wear2_Crack", (9.96, 10, 10.6, 13.4, -34.5, -31.7), "Left", "crack")
        decal(hall, "Heron", (-1.3, 1.3, 5.75, 8.35, -40, -39.96), "Back", "heron")
    return hall.parts


def grey_hall(ids):
    hall = Hall(ids, "Grey_", GREY_X)
    flat = {
        "floor": GREY_FLOOR,
        "wall": GREY_WALL,
        "ceiling": GREY_CEILING,
        "bank": kit.TEAL,
        "pane": PANE_COLOUR,
        "dark": GREY_WALL,
    }
    for name, (box, role) in SHELL.items():
        extra = {"Transparency": 0.6} if role == "pane" else {}
        if role == "ceiling":
            extra["CastShadow"] = False
        hall.add(name, box, flat[role], "Plastic", solid=True, **extra)
    bands(hall, "Band", BAND, 3.5, 5.5, kit.TEAL, "Plastic")
    return hall.parts


def swatches(ids):
    hall = Hall(ids, "Swatch_", SWATCH_X)
    hall.add("Floor", (-62, 62, -1, 0, -4, 24), GREY_WALL, solid=True)
    for i, key in enumerate(kit.SURFACES):
        left = -58.5 + i * SWATCH_PITCH
        for n, finish in enumerate(kit.FINISHES):
            x0 = left + n * 9
            hall.surface("%s_%s" % (key, finish), (x0, x0 + 8, 0, 8, -0.5, 0), key, finish, solid=True)  # fmt: skip
        middle = left + 9 + 4
        plate = hall.add(
            "%s_Plate" % key,
            (middle - PLATE[0] / 2, middle + PLATE[0] / 2,
             PLATE_Y - PLATE[1] / 2, PLATE_Y + PLATE[1] / 2, 0, 0.08),
            kit.WORN_PLATE,
        )  # fmt: skip
        lettering(plate, "Back", [label(str(DENTED), kit.INK, TextSize=TEXT_SIZE)])
        card = hall.add("%s_Card" % key, (middle - 2.6, middle + 2.6, 3, 4.4, 0, 0.08), kit.CREAM)
        lettering(card, "Back", [label("SAMPLE ITEM", kit.INK, TextSize=TEXT_SIZE)])
        hall.add("%s_Mark" % key, (middle - 0.5, middle + 0.5, 0, 0.05, SWATCH_VIEW - 0.5, SWATCH_VIEW + 0.5), kit.CREAM)  # fmt: skip
    return hall.parts


def spawn():
    hall = Hall({}, "")
    hall.add(
        "Spawn", (-2, 2, 0, 1, -4, -1), None, class_name="SpawnLocation", Transparency=1,
        Neutral=True, Duration=0,
    )  # fmt: skip
    return hall.parts


def material_files(ids):
    """File name to text, for each variant whose colour and roughness ids both exist."""
    files = {}
    for key, surface in kit.SURFACES.items():
        for finish in kit.FINISHES:
            found = kit.variant_ids(ids, key, finish)
            if not found:
                continue
            properties = {
                "BaseMaterial": surface["material"],
                "ColorMap": "rbxassetid://%d" % found[0],
                "RoughnessMap": "rbxassetid://%d" % found[1],
                "StudsPerTile": surface["studs"],
                "MaterialPattern": "Regular",
            }
            model = {"className": "MaterialVariant", "properties": properties}
            files[kit.variant_name(key, finish) + ".model.json"] = json.dumps(model, indent=2) + "\n"
    return files


def model_text(parts):
    lines = ",\n".join("    " + json.dumps(entry) for entry in parts)
    return '{\n  "className": "Folder",\n  "children": [\n%s\n  ]\n}\n' % lines


# ---------------------------------------------------------------------------
# Checks, on the JSON that Rojo will build.


def load(text):
    entries = json.loads(text)["children"]
    boxes = []
    for entry in entries:
        box = Box("SchoolKit", entry)
        box.entry = entry
        boxes.append(box)
    return boxes


def texts(box):
    for gui in box.entry.get("children", []):
        for child in gui.get("children", []):
            if child["className"] == "TextLabel":
                yield child["properties"]["Text"]


def check_hall(boxes, where, fail):
    """Proud and shared faces, in one group of parts."""
    solid = [b for b in boxes if b.collides]
    details = [b for b in boxes if not b.collides]
    for box in details:
        for key in ("CanQuery", "CanTouch"):
            if box.props.get(key, True):
                fail("%s can be touched or queried" % box.name)
        on_a_face = any(
            all(overlap(box, wall, o) > EPS for o in range(3) if o != axis)
            and (
                (box.low[axis] >= wall.high[axis] - 1e-4 and box.high[axis] - wall.high[axis] <= 0.1 + 1e-4)
                or (box.high[axis] <= wall.low[axis] + 1e-4 and wall.low[axis] - box.low[axis] <= 0.1 + 1e-4)
            )
            for wall in solid
            for axis in range(3)
        )
        if box.class_name != "SpawnLocation" and not on_a_face:
            fail("%s stands more than 0.1 proud of %s" % (box.name, where))

    for i, a in enumerate(boxes):
        for b in boxes[i + 1 :]:
            for axis in range(3):
                others = [o for o in range(3) if o != axis]
                if any(overlap(a, b, o) <= 1e-4 for o in others):
                    continue
                for side, way in ((a.low, b.low), (a.high, b.high)):
                    if abs(side[axis] - way[axis]) > 1e-4:
                        continue
                    point = [0.0, 0.0, 0.0]
                    for o in others:
                        point[o] = (max(a.low[o], b.low[o]) + min(a.high[o], b.high[o])) / 2
                    point[axis] = side[axis] + (-0.001 if side is a.low else 0.001)
                    # A face pressed against something solid is never seen.
                    if not any(
                        s is not a and s is not b
                        and all(s.low[n] - EPS <= point[n] <= s.high[n] + EPS for n in range(3))
                        for s in solid
                    ):
                        fail("%s and %s share a face" % (a.name, b.name))


def check(outputs, materials, ids):
    failures = []
    fail = failures.append
    halls = {name: load(text) for name, text in outputs.items()}
    kit_parts, grey_parts = halls["Kit"], halls["Grey"]

    for name, boxes in halls.items():
        check_hall(boxes, name, fail)
        for box in boxes:
            if not box.name.startswith(PREFIX):
                fail("%s does not start with %s" % (box.name, PREFIX))
            if box.class_name == "MeshPart" or "MeshId" in box.props:
                fail("%s is a mesh" % box.name)
            variant = box.props.get("MaterialVariant")
            if variant and variant + ".model.json" not in materials:
                fail("%s uses %s, which has no file" % (box.name, variant))

    def colliding(boxes, dx):
        return sorted(
            (tuple(round(v - (dx if n == 0 else 0), 4) for n, v in enumerate(b.low)),
             tuple(round(v - (dx if n == 0 else 0), 4) for n, v in enumerate(b.high)))
            for b in boxes if b.collides
        )  # fmt: skip

    if colliding(kit_parts, 0) != colliding(grey_parts, GREY_X):
        fail("the two halls do not have identical colliding boxes")

    # Exactly three signs of neglect, away from where players jump and slide.
    wear = [b for b in kit_parts if "_Wear" in b.name]
    signs = {int(re.search(r"_Wear(\d)", b.name).group(1)) for b in wear}
    worn_colour = rgb(kit.WORN_PLATE)
    worn_bank = [
        b for b in kit_parts
        if b.props.get("MaterialVariant", "").endswith("_Worn") or b.props.get("Color") == worn_colour
    ]  # fmt: skip
    x, way, z0, z1 = BANKS["Bank2"][:4]
    for box in worn_bank:
        if not (z0 - EPS <= box.centre[2] <= z1 + EPS and box.high[1] <= 7 + EPS and box.centre[0] < 0):
            fail("%s is worn but is not on bank 2" % box.name)
    if signs != {1, 2} or not worn_bank or not any(b.name.endswith("_%d_Dent" % DENTED) for b in kit_parts):  # fmt: skip
        fail("the hallway must have exactly three signs of neglect: stain, peeling paint, locker")
    for box in wear:
        if box.low[1] < 9:
            fail("%s is wear below y 9, where players jump and slide" % box.name)
        if "_Wear1" in box.name and "Color" in box.props:
            colour = [round(c * 255) for c in box.props["Color"]]
            if not all(low <= c <= high for c, low, high in zip(colour, kit.STAIN_DARKEST, kit.STAIN)):
                fail("%s is outside the stain colour range" % box.name)

    numbers = [int(t) for b in kit_parts for t in texts(b) if t.isdigit()]
    if len(set(numbers)) != len(numbers) or sorted(numbers) != list(range(101, 125)):
        fail("the lockers must be numbered 101 to 124, each once")
    decals = sum(c["className"] == "Decal" for b in kit_parts for c in b.entry.get("children", []))
    if decals > 3:
        fail("the hallway has %d decals, more than 3" % decals)
    if len(kit_parts) >= 260:
        fail("the hallway has %d parts, and the target is under 260" % len(kit_parts))

    if TEXT_SIZE / PPS * DIGIT_RATIO < MIN_DIGIT:
        fail("locker digits are under %s studs tall" % MIN_DIGIT)
    for name, (text, background) in kit.TEXT_PAIRS.items():
        if kit.contrast(text, background) < MIN_CONTRAST:
            fail("the %s has too little contrast" % name)

    # Every material, image and used id is in the asset list.
    listed = kit.ASSETS_PATH.read_text(encoding="utf-8")
    names = [image + ".png" for image in kit.IMAGES]
    names += [kit.variant_name(key, finish) for key in kit.SURFACES for finish in kit.FINISHES]
    for name in names:
        if name not in listed:
            fail("docs/assets.md does not list %s" % name)
    generated = "".join(outputs.values()) + "".join(materials.values())
    used = set(re.findall(r"rbxassetid://(\d+)", generated))
    used |= {str(value) for value in ids.values() if value}
    for asset in sorted(used):
        if not re.search(r"(?<!\d)%s(?!\d)" % asset, listed):
            fail("docs/assets.md does not list the asset id %s" % asset)
    return sorted(set(failures)), len(kit_parts)


def generate(ids):
    """Returns ({hall name: text}, {material file name: text}, failures, parts in the Kit hall)."""
    outputs = {
        "Kit": model_text(kit_hall(ids)),
        "Grey": model_text(grey_hall(ids)),
        "Swatches": model_text(swatches(ids)),
        "Markers": model_text(spawn()),
    }
    materials = material_files(ids)
    failures, count = check(outputs, materials, ids)
    return outputs, materials, failures, count


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    checking = bool(arguments)
    outputs, materials, failures, count = generate(kit.read_ids())
    expected = {MAP_DIR / (name + ".model.json"): text for name, text in outputs.items()}
    expected.update({kit.MATERIAL_DIR / name: text for name, text in materials.items()})

    # Anything else in these folders would be built into the place without being checked.
    extra = []
    for folder in (MAP_DIR, kit.MATERIAL_DIR):
        if folder.is_dir():
            extra += [
                path for path in sorted(folder.iterdir())
                if path not in expected and path.name not in ("README.md", ".DS_Store")
            ]  # fmt: skip
    for path in extra:
        # A variant left over after an id is taken out again is this script's own to remove.
        if checking or not (path.parent == kit.MATERIAL_DIR and path.name.startswith("Kit_")):
            failures.append("%s was not generated by this script" % path.relative_to(ROOT))
    if checking:
        failures += [
            "%s is stale: run python3 tools/kit/build_hallway.py" % path.relative_to(ROOT)
            for path, text in expected.items()
            if not path.is_file() or path.read_bytes() != text.encode("utf-8")
        ]
    if failures:
        for failure in failures:
            print("FAIL: %s" % failure, file=sys.stderr)
        return 1
    if not checking:
        for path in extra:
            path.unlink()
        for path, text in expected.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text.encode("utf-8"))
    print(
        "All hallway checks passed: %d parts in the hall, %d material variants%s."
        % (count, len(materials), "" if checking else ". Wrote them")
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
