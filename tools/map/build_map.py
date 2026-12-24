#!/usr/bin/env python3
"""Generates the small school map and its top-down picture, and checks the generated parts.

Usage: python3 tools/map/build_map.py          check, then write map/ and docs/maps/
       python3 tools/map/build_map.py --check  check, and fail if the committed files are stale

Coordinates are studs: X east, Z south (north is -Z). Rectangles are (x0, x1, z0, z1).
The floor is y = 0. Edit the layout below and run this again; never edit the output by hand.
"""

import json
import math
import multiprocessing
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MAP_DIR = ROOT / "map"
SVG_PATH = ROOT / "docs" / "maps" / "small-school.svg"
CONFIG_PATH = ROOT / "src" / "shared" / "GameConfig.luau"

# ---------------------------------------------------------------------------
# Layout

WALL_HEIGHT = 14
ROOF_TOP = 15
DOOR_WIDTH = 10
DOOR_HEIGHT = 10
WINDOW_WIDTH = 8
WINDOW_BOTTOM, WINDOW_TOP = 3.5, 7.5
BANK_LENGTH = 12
BANK_HEIGHT = 7
BAND_BOTTOM, BAND_TOP = 3.5, 5.5
STRIP_TOP = 4
TABLE_HEIGHT = 3
GAP_WIDTHS = (5, 6)
GAP_RUN_UP = 8  # clear floor needed on each side of a low gap, to build up a slide
BODY_HEIGHT = 5
# A runner who clips a flat door jamb stops dead. Beside each door the pier's collision is therefore
# cut back by JAMB_DEPTH at the jamb edge, sloping out to the wall face over JAMB_CHAMFER studs.
# A deeper cut lets the first-person camera closer to the wall. The round body that BodyService adds
# slides off a corner only while the middle of the body is clear of it, so it still needs the slope.
JAMB_CHAMFER = 2
JAMB_DEPTH = 0.6
GAP_EDGE = 0.25  # dark surround that sets a gap's yellow strip apart from the hall colour bands
# Longest clear view, in studs. SIGHT_LIMIT is the rule. The two longer limits were accepted for
# views that exist only because of the low gaps: a standing player looking down through them, and a
# sliding player looking out under the walls. With the gaps closed, every view must keep to
# SIGHT_LIMIT, so that nothing else can use the looser ones.
SIGHT_LIMIT = 100
DOWNWARD_SIGHT_LIMIT = 135
SLIDE_SIGHT_LIMIT = 135
GAP_COUNT = 4
PROUD = 0.05  # how far a colour band shows past its wall
INSET = 0.01  # keeps a band or strip end off the edge of an opening, so faces never flicker

# name: (interior rectangle, width, band colour). N and S run along X, E and W along Z.
HALLS = {
    "N": ((-68, 28, -48, -28), 20, (0, 114, 178)),
    "E": ((8, 28, -48, 48), 20, (213, 94, 0)),
    "S": ((-68, 28, 32, 48), 16, (240, 228, 66)),
    "W": ((-68, -52, -48, 48), 16, (0, 158, 115)),
}
HALL_NAMES = {"N": "North", "E": "East", "S": "South", "W": "West"}
COLOUR_NAMES = {"N": "blue", "E": "orange", "S": "yellow", "W": "green"}

ROOMS = {
    "A": (-50, -23, -26, 30),
    "B": (-21, 6, -26, 30),
    "C": (-46, -6, 50, 66),
    "D": (-46, -6, -66, -50),
    "L": (30, 68, -20, 24),
}
CLASSROOMS = ("A", "B", "C", "D")

WALLS = {
    "OuterWest": (-70, -68, -50, 50),
    "NorthHallNorth": (-68, 30, -50, -48),
    "SouthHallSouth": (-68, 30, 48, 50),
    "EastHallEast": (28, 30, -48, 48),
    "RoomDWest": (-48, -46, -68, -50),
    "RoomDEast": (-6, -4, -68, -50),
    "RoomDNorth": (-46, -6, -68, -66),
    "RoomCWest": (-48, -46, 50, 68),
    "RoomCEast": (-6, -4, 50, 68),
    "RoomCSouth": (-46, -6, 66, 68),
    "LockerAreaNorth": (30, 68, -22, -20),
    "LockerAreaSouth": (30, 68, 24, 26),
    "LockerAreaEast": (68, 70, -22, 26),
    "BlockNorth": (-52, 8, -28, -26),
    "BlockSouth": (-52, 8, 30, 32),
    "BlockWest": (-52, -50, -26, 30),
    "BlockEast": (6, 8, -26, 30),
    "DividerAB": (-23, -21, -26, 30),
}
ROOF = (-72, 70, -68, 68)

# (wall, from, to) along the wall's long axis.
DOORS = [
    ("BlockWest", -11, -1),
    ("BlockWest", 8, 18),
    ("BlockEast", -23, -13),
    ("BlockEast", 4, 14),
    ("SouthHallSouth", -43, -33),
    ("SouthHallSouth", -18, -8),
    ("NorthHallNorth", -44, -34),
    ("NorthHallNorth", -19, -9),
    ("EastHallEast", -3, 7),
    ("EastHallEast", 10, 20),
]
WINDOWS = [
    ("BlockWest", -22, -14),
    ("BlockEast", -7, 1),
    ("SouthHallSouth", -29, -21),
    ("NorthHallNorth", -30, -22),
]
# (name, wall, from, to): holes at floor level, Slide.GapHeight high, to slide through. They are
# not ways out. "LockerDivider" is the block of lockers in the locker area.
GAPS = [
    ("G1", "DividerAB", 16, 22),
    ("G2", "BlockSouth", -40, -34),
    ("G3", "BlockNorth", -11, -5),
    ("G4", "LockerDivider", 8, 14),
]

# (hall, wall cut for the bank, from, to, backing wall behind it)
BANKS = [
    ("N", "NorthHallNorth", -66, -54, (-66, -54, -52, -50)),
    ("N", "NorthHallNorth", 4, 16, (4, 16, -52, -50)),
    ("S", "SouthHallSouth", -66, -54, (-66, -54, 50, 52)),
    ("S", "SouthHallSouth", 4, 16, (4, 16, 50, 52)),
    ("E", "EastHallEast", -44, -32, (30, 32, -44, -32)),
    ("E", "EastHallEast", 32, 44, (30, 32, 32, 44)),
    ("W", "OuterWest", -30, -18, (-72, -70, -30, -18)),
    ("W", "OuterWest", 18, 30, (-72, -70, 18, 30)),
]
DIVIDER = (40, 44, -14, 18)  # lockers in the locker area, with wall above

TABLES = {
    "A": [(x0, x0 + 4, z0, z0 + 8) for x0 in (-43, -33) for z0 in (-19, -4)],
    "B": [(x0, x0 + 4, z0, z0 + 8) for x0 in (-15, -5) for z0 in (-19, -4)],
    "C": [(-39, -31, 56, 60), (-21, -13, 56, 60)],
    "D": [(-39, -31, -60, -56), (-21, -13, -60, -56)],
}

# The hall side of every wall that faces a hall: (hall, axis the face runs along, plane, from, to,
# direction from the wall into the hall, wall that carries the openings). Outer faces run the whole
# hall, through the corner squares.
HALL_FACES = [
    ("N", "x", -48, -68, 28, 1, "NorthHallNorth"),
    ("N", "x", -28, -52, 8, -1, "BlockNorth"),
    ("S", "x", 48, -68, 28, -1, "SouthHallSouth"),
    ("S", "x", 32, -52, 8, 1, "BlockSouth"),
    ("E", "z", 28, -48, 48, -1, "EastHallEast"),
    ("E", "z", 8, -28, 32, 1, "BlockEast"),
    ("W", "z", -68, -48, 48, 1, "OuterWest"),
    ("W", "z", -52, -28, 32, -1, "BlockWest"),
]

STUDENT_SPAWNS = [(x, 0.5, z) for x in (52, 60) for z in (-16, -8, 0)]
CHASER_SPAWN = (-62, 0.5, 42)
TASK_SPOTS = {
    "A": [(-41, 4, -15), (-31, 4, 0), (-30, 4, 27)],
    "B": [(-13, 4, -15), (-3, 4, 0), (-8, 4, 27)],
    "C": [(-35, 4, 58), (-17, 4, 58), (-26, 4, 65)],
    "D": [(-35, 4, -58), (-17, 4, -58), (-26, 4, -65)],
}
LOCKER_MARKER_HEIGHT = 3.5

WALL_COLOUR = (180, 180, 175)
TABLE_COLOUR = (120, 115, 110)
ROOF_COLOUR = (95, 95, 100)
LOCKER_COLOUR = (135, 140, 145)
PANE_COLOUR = (200, 215, 220)
PANE_TRANSPARENCY = 0.6
STRIP_COLOUR = (255, 221, 0)
EDGE_COLOUR = (25, 25, 25)
SLIPPERY = {
    "PhysicalProperties": {
        "density": 0.7,
        "friction": 0,
        "elasticity": 0,
        "frictionWeight": 100,
        "elasticityWeight": 1,
        "acousticAbsorption": 1,  # Rojo rejects the set without it
    }
}

FILES = ("Walls", "Collision", "Colours", "Lockers", "Tables", "Windows", "Roof", "Markers")


def default_layout():
    """The layout as one dictionary, so that checks can be tried against a broken copy."""
    return {
        "walls": dict(WALLS),
        "doors": list(DOORS),
        "windows": list(WINDOWS),
        "gaps": list(GAPS),
        "banks": list(BANKS),
        "student_spawns": list(STUDENT_SPAWNS),
        "chaser_spawn": CHASER_SPAWN,
    }


def read_config():
    """The GameConfig values the map depends on."""
    text = CONFIG_PATH.read_text(encoding="utf-8")

    def value(table, key):
        block = re.search(r"\b%s = table\.freeze\(\{(.*?)\n\t\}\)" % table, text, re.S)
        found = block and re.search(r"\b%s = ([0-9.]+)," % key, block.group(1))
        if not found:
            raise SystemExit("Cannot read %s.%s from %s" % (table, key, CONFIG_PATH))
        return float(found.group(1))

    return {
        "gap_height": value("Slide", "GapHeight"),
        "chaser_distance": value("Spawn", "ChaserDistance"),
        "eye_height": value("View", "StandEyeHeight"),
        "slide_eye_height": value("View", "SlideEyeHeight"),
    }


# ---------------------------------------------------------------------------
# Parts


def number(value):
    value = round(float(value), 4)
    return int(value) if value == int(value) else value


def part(name, box, colour=None, class_name="Part", solid=True, **properties):
    """box is (x0, x1, y0, y1, z0, z1)."""
    x0, x1, y0, y1, z0, z1 = box
    centre = [number((x0 + x1) / 2), number((y0 + y1) / 2), number((z0 + z1) / 2)]
    props = {
        "Anchored": True,
        "CFrame": centre + [1, 0, 0, 0, 1, 0, 0, 0, 1],
        "Size": [number(x1 - x0), number(y1 - y0), number(z1 - z0)],
    }
    if colour:
        props["Color"] = [round(channel / 255, 6) for channel in colour]
    if not solid:
        props.update(CanCollide=False, CanQuery=False, CanTouch=False)
    props.update(properties)
    return {"name": name, "className": class_name, "properties": props}


def column(rect, y0=0, y1=WALL_HEIGHT):
    return (rect[0], rect[1], y0, y1, rect[2], rect[3])


def runs_along(rect):
    return "x" if rect[1] - rect[0] >= rect[3] - rect[2] else "z"


def span(rect, start, end):
    """The piece of a wall rectangle from start to end along its long axis."""
    if runs_along(rect) == "x":
        return (start, end, rect[2], rect[3])
    return (rect[0], rect[1], start, end)


def wall_rect(layout, wall):
    return DIVIDER if wall == "LockerDivider" else layout["walls"][wall]


def gap_rect(layout, gap):
    return span(wall_rect(layout, gap[1]), gap[2], gap[3])


def wall_openings(layout, wall):
    """Everything cut out of a wall, as (from, to, y0, y1)."""
    found = [(a, b, 0, DOOR_HEIGHT) for name, a, b in layout["doors"] if name == wall]
    found += [(a, b, WINDOW_BOTTOM, WINDOW_TOP) for name, a, b in layout["windows"] if name == wall]
    found += [(a, b, 0, BANK_HEIGHT) for _, name, a, b, _ in layout["banks"] if name == wall]
    return found


def split_wall(rect, openings, top=WALL_HEIGHT):
    """Cuts a wall around its openings into boxes that do not overlap: (from, to, y0, y1)."""
    low, high = (rect[0], rect[1]) if runs_along(rect) == "x" else (rect[2], rect[3])
    cuts = sorted({low, high} | {v for a, b, _, _ in openings for v in (a, b) if low < v < high})
    heights = sorted({0, top} | {v for _, _, y0, y1 in openings for v in (y0, y1)})
    columns = []
    for a, b in zip(cuts, cuts[1:]):
        solid = []
        for y0, y1 in zip(heights, heights[1:]):
            if any(oa <= a and b <= ob and o0 <= y0 and y1 <= o1 for oa, ob, o0, o1 in openings):
                continue
            if solid and solid[-1][1] == y0:
                solid[-1] = (solid[-1][0], y1)
            else:
                solid.append((y0, y1))
        if columns and columns[-1][1] == a and columns[-1][2] == solid:
            columns[-1] = (columns[-1][0], b, solid)
        else:
            columns.append((a, b, solid))
    return [(a, b, y0, y1) for a, b, solid in columns for y0, y1 in solid]


def gap_openings(layout, config, wall):
    return [(a, b, 0, config["gap_height"]) for _, name, a, b in layout["gaps"] if name == wall]


def door_jambs(layout, wall, start, end):
    """How the wall piece from start to end splits, if a door borders it, else None.

    Returns (from, to, half core, depth, into) stretches, in order along the wall. Where depth is
    zero the stretch is a plain wall. Where it is not, it is a jamb, at most JAMB_CHAMFER long,
    that collides as a core box of that half thickness with a wedge on each face of it, rising from
    nothing at the jamb edge to that depth. into points from the edge into the pier.
    """
    low = any(name == wall and b == start for name, a, b in layout["doors"])
    high = any(name == wall and a == end for name, a, b in layout["doors"])
    if not (low or high):
        return None
    # Two doors on a narrow pier share it, at the same slope.
    length = min(JAMB_CHAMFER, (end - start) / (low + high))
    rect = layout["walls"][wall]
    half = min(rect[1] - rect[0], rect[3] - rect[2]) / 2
    depth = JAMB_DEPTH * length / JAMB_CHAMFER
    stretches = []
    if low:
        stretches.append((start, start + length, half - depth, depth, 1))
    if high:
        stretches.append((end - length, end, half - depth, depth, -1))
    first, last = start + length * low, end - length * high
    if last > first:
        stretches.append((first, last, half, 0, 0))
    return sorted(stretches)


def collision_part(name, box, class_name="Part", rotation=None):
    """An invisible frictionless part. rotation is (right, up, back), for a wedge."""
    entry = part(
        name,
        box,
        class_name=class_name,
        CanQuery=False,
        CanTouch=False,
        CastShadow=False,
        Transparency=1,
        CustomPhysicalProperties=SLIPPERY,
    )
    if rotation:
        entry["properties"]["CFrame"][3:] = [
            number(axis[n]) for n in range(3) for axis in rotation
        ]
        size = entry["properties"]["Size"]
        entry["properties"]["Size"] = [
            number(sum(abs(axis[n]) * size[n] for n in range(3))) for axis in rotation
        ]
    return entry


def build_collision(layout, config):
    """Invisible collision for the piers beside doors."""
    parts = []
    for name, rect in layout["walls"].items():
        along_x = runs_along(rect) == "x"
        middle = (rect[2] + rect[3]) / 2 if along_x else (rect[0] + rect[1]) / 2

        def area(start, end, y0, y1, near, far):
            near, far = sorted((near, far))
            if along_x:
                return (start, end, y0, y1, near, far)
            return (near, far, y0, y1, start, end)

        openings = wall_openings(layout, name) + gap_openings(layout, config, name)
        for index, (a, b, y0, y1) in enumerate(split_wall(rect, openings), 1):
            stretches = door_jambs(layout, name, a, b) if y0 == 0 else None
            jambs = [stretch for stretch in stretches or [] if stretch[3]]
            for order, (start, end, core, depth, into) in enumerate(jambs, 1):
                label = "Jamb_%s_%02d_%d" % (name, index, order)
                box = area(start, end, y0, y1, middle - core, middle + core)
                parts.append(collision_part(label, box))
                for side, way in (("a", -1), ("b", 1)):
                    face = middle + way * core
                    box = area(start, end, y0, y1, face, face + way * depth)
                    back = (into, 0, 0) if along_x else (0, 0, into)
                    up = (0, 0, way) if along_x else (way, 0, 0)
                    right = (
                        up[1] * back[2] - up[2] * back[1],
                        up[2] * back[0] - up[0] * back[2],
                        up[0] * back[1] - up[1] * back[0],
                    )
                    rotation = (right, up, back)
                    parts.append(collision_part(label + side, box, "WedgePart", rotation))
    return parts


def build_walls(layout, config):
    parts = []
    for name, rect in layout["walls"].items():
        openings = wall_openings(layout, name)
        openings += gap_openings(layout, config, name)
        for index, (a, b, y0, y1) in enumerate(split_wall(rect, openings), 1):
            label = "%s_%02d" % (name, index)
            stretches = door_jambs(layout, name, a, b) if y0 == 0 else None
            stretches = stretches or [(a, b, 0, 0, 0)]
            for order, (start, end, _, depth, _) in enumerate(stretches):
                suffix = "abc"[order] if len(stretches) > 1 else ""
                box = column(span(rect, start, end), y0, y1)
                entry = part(label + suffix, box, WALL_COLOUR)
                if depth:
                    # Still seen and hit by rays, but its collision parts are what a body meets.
                    entry["properties"]["CanCollide"] = False
                parts.append(entry)
    for index, (hall, _, _, _, backing) in enumerate(layout["banks"], 1):
        parts.append(part("Backing_%s%d" % (hall, index), column(backing), WALL_COLOUR))
    parts.append(part("LockerDividerTop", column(DIVIDER, BANK_HEIGHT), WALL_COLOUR))
    return parts


def band_box(axis, plane, start, end, y0, y1):
    low, high = plane - PROUD, plane + PROUD
    if axis == "x":
        return (start, end, y0, y1, low, high)
    return (low, high, y0, y1, start, end)


def build_colours(layout, config):
    parts = []
    for hall, axis, plane, start, end, into, wall in HALL_FACES:
        openings = wall_openings(layout, wall)
        # At corners the bands along X take the corner and the bands along Z stop against them.
        if axis == "z":
            start, end = start + PROUD, end - PROUD
        elif wall.startswith("Block"):
            start, end = start - PROUD, end + PROUD
        else:
            # The wall meets another wall here, so stop just inside its face.
            start, end = start + INSET, end - INSET
        pieces, at = [], start
        for a, b, _, _ in sorted(openings):
            if a - INSET > at:
                pieces.append((at, a - INSET))
            at = max(at, b + INSET)
        if end > at:
            pieces.append((at, end))
        pieces = [(a, b, BAND_BOTTOM) for a, b in pieces]
        for _, name, low, high in layout["gaps"]:
            if name != wall:
                continue
            split = []
            for a, b, bottom in pieces:
                if not a < low < high < b:
                    split.append((a, b, bottom))
                    continue
                left, right = low - GAP_EDGE, high + GAP_EDGE
                above = STRIP_TOP + GAP_EDGE
                split += [(a, left, bottom), (left, right, above), (right, b, bottom)]
            pieces = split
        for index, (a, b, bottom) in enumerate(pieces, 1):
            label = "Band_%s_%s_%02d" % (hall, wall, index)
            box = band_box(axis, plane, a, b, bottom, BAND_TOP)
            parts.append(part(label, box, HALLS[hall][2], solid=False, CastShadow=False))

    bottom = config["gap_height"] + INSET
    for name, wall, a, b in layout["gaps"]:
        rect = wall_rect(layout, wall)
        if runs_along(rect) == "x":
            axis, faces = "x", (("North", rect[2]), ("South", rect[3]))
        else:
            axis, faces = "z", (("West", rect[0]), ("East", rect[1]))
        for side, plane in faces:
            box = band_box(axis, plane, a + INSET, b - INSET, bottom, STRIP_TOP)
            label = "GapStrip_%s_%s" % (name, side)
            parts.append(part(label, box, STRIP_COLOUR, solid=False, CastShadow=False))
            for piece, start, end, y0, y1 in (
                ("Low", a - GAP_EDGE, a + INSET, bottom, STRIP_TOP),
                ("High", b - INSET, b + GAP_EDGE, bottom, STRIP_TOP),
                ("Top", a - GAP_EDGE, b + GAP_EDGE, STRIP_TOP, STRIP_TOP + GAP_EDGE),
            ):
                box = band_box(axis, plane, start, end, y0, y1)
                label = "GapEdge_%s_%s_%s" % (name, side, piece)
                parts.append(part(label, box, EDGE_COLOUR, solid=False, CastShadow=False))
    return parts


def build_lockers(layout, config):
    parts = []
    for index, (hall, wall, a, b, _) in enumerate(layout["banks"], 1):
        rect = span(layout["walls"][wall], a, b)
        label = "Lockers_%s%d" % (hall, index)
        parts.append(part(label, column(rect, 0, BANK_HEIGHT), HALLS[hall][2]))
    openings = gap_openings(layout, config, "LockerDivider")
    pieces = split_wall(DIVIDER, openings, BANK_HEIGHT)
    for index, (a, b, y0, y1) in enumerate(pieces, 1):
        label = "Lockers_Divider" + ("_%02d" % index if len(pieces) > 1 else "")
        parts.append(part(label, column(span(DIVIDER, a, b), y0, y1), LOCKER_COLOUR))
    return parts


def build_tables():
    return [
        part("Table_%s%d" % (room, index), column(rect, 0, TABLE_HEIGHT), TABLE_COLOUR)
        for room, rects in TABLES.items()
        for index, rect in enumerate(rects, 1)
    ]


def build_windows(layout):
    parts = []
    for index, (wall, a, b) in enumerate(layout["windows"], 1):
        box = column(span(layout["walls"][wall], a, b), WINDOW_BOTTOM, WINDOW_TOP)
        label = "Window_%s_%d" % (wall, index)
        parts.append(part(label, box, PANE_COLOUR, Transparency=PANE_TRANSPARENCY))
    return parts


def marker(name, tag, position, size, class_name="Part", **properties):
    x, y, z = position
    half = [s / 2 for s in size]
    box = (x - half[0], x + half[0], y - half[1], y + half[1], z - half[2], z + half[2])
    return part(
        name,
        box,
        class_name=class_name,
        solid=False,
        Transparency=1,
        CastShadow=False,
        Tags=[tag],
        **properties,
    )


def build_markers(layout):
    parts = []
    for index, position in enumerate(layout["student_spawns"], 1):
        parts.append(
            marker(
                "StudentSpawn_%d" % index,
                "StudentSpawn",
                position,
                (4, 1, 4),
                class_name="SpawnLocation",
                Neutral=True,
                Duration=0,
            )
        )
    # No rotation, so the chaser faces north (-Z).
    parts.append(marker("ChaserSpawn", "ChaserSpawn", layout["chaser_spawn"], (4, 1, 4)))
    for room, spots in TASK_SPOTS.items():
        for index, position in enumerate(spots, 1):
            parts.append(marker("TaskSpot_%s%d" % (room, index), "TaskSpot", position, (1, 1, 1)))
    for index, (hall, wall, a, b, _) in enumerate(layout["banks"], 1):
        rect = span(layout["walls"][wall], a, b)
        x, z = (rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2
        into = next(face[5] for face in HALL_FACES if face[6] == wall)
        # One stud in front of the bank's face, which is half the wall's thickness from its middle.
        if runs_along(rect) == "x":
            z = (rect[3] if into > 0 else rect[2]) + into
        else:
            x = (rect[1] if into > 0 else rect[0]) + into
        position = (x, LOCKER_MARKER_HEIGHT, z)
        parts.append(marker("Locker_%s%d" % (hall, index), "Locker", position, (1, 1, 1)))
    return parts


def build_models(layout, config):
    """File name to the text of its .model.json, one part per line."""
    groups = {
        "Walls": build_walls(layout, config),
        "Collision": build_collision(layout, config),
        "Colours": build_colours(layout, config),
        "Lockers": build_lockers(layout, config),
        "Tables": build_tables(),
        "Windows": build_windows(layout),
        "Roof": [part("Roof", column(ROOF, WALL_HEIGHT, ROOF_TOP), ROOF_COLOUR, CastShadow=False)],
        "Markers": build_markers(layout),
    }
    models = {}
    for name in FILES:
        lines = ",\n".join("    " + json.dumps(entry) for entry in groups[name])
        models[name] = '{\n  "className": "Folder",\n  "children": [\n%s\n  ]\n}\n' % lines
    return models


# ---------------------------------------------------------------------------
# Checks. These read the generated JSON back, so they test the parts that Rojo will build.

EPS = 1e-6


class Span:
    """A bare box, given as (x0, x1, y0, y1, z0, z1)."""

    collides, transparency = True, 0

    def __init__(self, area):
        self.low = [area[0], area[2], area[4]]
        self.high = [area[1], area[3], area[5]]


class Box:
    def __init__(self, group, entry):
        props = entry["properties"]
        centre, size = props["CFrame"][:3], props["Size"]
        self.group = group
        self.name = entry["name"]
        self.class_name = entry["className"]
        self.props = props
        frame = props["CFrame"][3:]
        self.rotation = [frame[0:3], frame[3:6], frame[6:9]]
        self.local_size = size
        world = [sum(abs(self.rotation[n][k]) * size[k] for k in range(3)) for n in range(3)]
        self.low = [c - s / 2 for c, s in zip(centre, world)]
        self.high = [c + s / 2 for c, s in zip(centre, world)]
        self.centre = centre
        self.size = world
        self.collides = props.get("CanCollide", True)
        self.transparency = props.get("Transparency", 0)
        self.tags = props.get("Tags", [])

    def contains(self, x, y, z):
        if not all(low < v < high for v, low, high in zip((x, y, z), self.low, self.high)):
            return False
        if self.class_name != "WedgePart":
            return True
        offset = [v - c for v, c in zip((x, y, z), self.centre)]
        local = [sum(self.rotation[n][k] * offset[n] for n in range(3)) for k in range(3)]
        # A wedge fills what is under the slope from its front bottom edge to its back top edge.
        return local[1] / self.local_size[1] < local[2] / self.local_size[2]


def parse_models(models):
    return [Box(name, entry) for name in FILES for entry in json.loads(models[name])["children"]]


def overlap(a, b, axis):
    return min(a.high[axis], b.high[axis]) - max(a.low[axis], b.low[axis])


def frange(start, end, step):
    """Sample points at the middle of each step, so they never sit on a part's face."""
    return [start + step * (i + 0.5) for i in range(int(round((end - start) / step)))]


def clear_runs(solid, rect, side, y0, y1):
    """Stretches of one side of a room where nothing collides between y0 and y1, through the wall."""
    x0, x1, z0, z1 = rect
    along = "z" if side in ("west", "east") else "x"
    face, out = {"west": (x0, -1), "east": (x1, 1), "north": (z0, -1), "south": (z1, 1)}[side]
    start, end = (z0, z1) if along == "z" else (x0, x1)
    depths = [face + out * d for d in (0.1, 1.0, 1.9)]
    heights = frange(y0, y1, 0.5)

    def blocked(t):
        for depth in depths:
            x, z = (depth, t) if along == "z" else (t, depth)
            for y in heights:
                if any(box.contains(x, y, z) for box in solid):
                    return True
        return False

    runs = []
    for t in frange(start, end, 0.5):
        if blocked(t):
            continue
        if runs and abs(runs[-1][1] - (t - 0.25)) < EPS:
            runs[-1][1] = t + 0.25
        else:
            runs.append([t - 0.25, t + 0.25])
    return [(a, b) for a, b in runs]


def room_exits(solid, config):
    """Per room: doorways as (side, from, to), and crawl gaps the same way."""
    doors, gaps = {}, {}
    for room, rect in ROOMS.items():
        doors[room], gaps[room] = [], []
        for side in ("west", "east", "north", "south"):
            tall = clear_runs(solid, rect, side, 0, DOOR_HEIGHT)
            doors[room] += [(side, a, b) for a, b in tall]
            for a, b in clear_runs(solid, rect, side, 0, math.floor(config["gap_height"] * 2) / 2):
                if not any(ta <= a and b <= tb for ta, tb in tall):
                    gaps[room].append((side, a, b))
    return doors, gaps


def ray_intervals(rects, px, pz, dx, dz):
    """Where a ray (a whole line) is inside any rectangle, merged and sorted."""
    hits = []
    for x0, x1, z0, z1 in rects:
        enter, leave = -1e9, 1e9
        for p, d, low, high in ((px, dx, x0, x1), (pz, dz, z0, z1)):
            if abs(d) < 1e-12:
                if not low < p < high:
                    enter, leave = 1, 0
                    break
                continue
            a, b = (low - p) / d, (high - p) / d
            enter, leave = max(enter, min(a, b)), min(leave, max(a, b))
        if leave - enter > 1e-9:
            hits.append((enter, leave))
    merged = []
    for enter, leave in sorted(hits):
        if merged and enter <= merged[-1][1] + 1e-9:
            merged[-1][1] = max(merged[-1][1], leave)
        else:
            merged.append([enter, leave])
    return merged


def longest_sight_line(boxes, layout, eye, share=(0, 1)):
    """Longest clear level line at one eye height through any two corners. Panes can be seen through.

    At standing height the wall above each low gap blocks; at slide height the gaps are open.
    """
    rects = [
        (b.low[0], b.high[0], b.low[2], b.high[2])
        for b in boxes
        if b.transparency == 0 and b.low[1] < eye < b.high[1]
    ]
    inside = [hall[0] for hall in HALLS.values()] + list(ROOMS.values())
    for wall, a, b in layout["doors"] + layout["windows"]:
        inside.append(span(layout["walls"][wall], a, b))
    inside += [gap_rect(layout, gap) for gap in layout["gaps"]]
    corners = sorted({(x, z) for x0, x1, z0, z1 in rects for x in (x0, x1) for z in (z0, z1)})

    best, ends, first = 0, None, 0
    for i in range(share[0], len(corners), share[1]):
        ax, az = corners[i]
        for bx, bz in corners[i + 1 :]:
            length = math.hypot(bx - ax, bz - az)
            if length < 1e-6:
                continue
            dx, dz = (bx - ax) / length, (bz - az) / length
            # A hair to each side: grazing a corner is clear, running down a joint is not.
            for shift in (1e-5, -1e-5):
                px, pz = ax - dz * shift, az + dx * shift
                at = None
                for enter, leave in ray_intervals(rects, px, pz, dx, dz) + [[1e9, 1e9]]:
                    if at is not None and enter - at > best:
                        mx, mz = px + dx * (at + enter) / 2, pz + dz * (at + enter) / 2
                        if any(r[0] <= mx <= r[1] and r[2] <= mz <= r[3] for r in inside):
                            best, first = enter - at, i
                            ends = (
                                (px + dx * at, pz + dz * at),
                                (px + dx * enter, pz + dz * enter),
                            )
                    at = leave
    return best, ends, first


def ray_hits(boxes, px, pz, dx, dz):
    """(enter, leave, bottom, top) for every part a line passes over or under, in order."""
    hits = []
    for box in boxes:
        enter, leave = -1e9, 1e9
        for p, d, low, high in (
            (px, dx, box.low[0], box.high[0]),
            (pz, dz, box.low[2], box.high[2]),
        ):
            if abs(d) < 1e-12:
                if not low < p < high:
                    enter, leave = 1, 0
                    break
                continue
            a, b = (low - p) / d, (high - p) / d
            enter, leave = max(enter, min(a, b)), min(leave, max(a, b))
        if leave - enter > 1e-9:
            hits.append((enter, leave, box.low[1], box.high[1]))
    return sorted(hits)


def seen_looking_down(hits, start, eye):
    """Farthest point seen from an eye at `start` along a line, over every downward slope."""
    open_slopes = [(0.0, 1e9)]  # studs down per stud along, not yet blocked
    best = 0.0
    for enter, leave, low, high in hits:
        if leave <= start:
            continue
        near, far = enter - start, leave - start
        if near <= 0:
            return best
        slope = open_slopes[0][0]
        # The shallowest open slope sees farthest, until it meets the floor or this part.
        best = max(best, min(near, eye / slope if slope > 0 else 1e9))
        past = [((eye - low) / near, 1e9)]  # under it
        if high < eye:
            past.append((0.0, (eye - high) / far))  # over it
        open_slopes = sorted(
            (max(a, c), min(b, d))
            for a, b in open_slopes
            for c, d in past
            if max(a, c) <= min(b, d)
        )
        if not open_slopes:
            break
    return best


def longest_downward_line(boxes, layout, eye, share=(0, 1)):
    """Longest view from a standing eye looking level or down, which can pass under a low gap.

    From 4.5 studs up, looking under a 3.5 stud gap d studs away reaches the floor 4.5 * d studs
    away, so this can be far longer than the level view.
    """
    near = [b for b in boxes if b.transparency == 0 and b.low[1] < eye]
    inside = [hall[0] for hall in HALLS.values()] + list(ROOMS.values())
    for wall, a, b in layout["doors"] + layout["windows"]:
        inside.append(span(layout["walls"][wall], a, b))
    inside += [gap_rect(layout, gap) for gap in layout["gaps"]]
    corners = sorted(
        {(x, z) for b in near for x in (b.low[0], b.high[0]) for z in (b.low[2], b.high[2])}
    )

    best, ends, first = 0, None, 0
    for i in range(share[0], len(corners), share[1]):
        ax, az = corners[i]
        for bx, bz in corners[i + 1 :]:
            length = math.hypot(bx - ax, bz - az)
            if length < 1e-6:
                continue
            ux, uz = (bx - ax) / length, (bz - az) / length
            for shift, way in ((1e-5, 1), (1e-5, -1), (-1e-5, 1), (-1e-5, -1)):
                px, pz = ax - uz * shift, az + ux * shift
                dx, dz = ux * way, uz * way
                hits = ray_hits(near, px, pz, dx, dz)
                # The eye is farthest from what lies ahead when it has its back to a part.
                for start in {hit[1] + 1e-4 for hit in hits}:
                    x, z = px + dx * start, pz + dz * start
                    if not any(r[0] <= x <= r[1] and r[2] <= z <= r[3] for r in inside):
                        continue
                    if any(e < start < l and top > eye for e, l, _, top in hits):
                        continue
                    seen = seen_looking_down(hits, start, eye)
                    if seen > best:
                        best, ends, first = seen, ((x, z), (x + dx * seen, z + dz * seen)), i
    return best, ends, first


def run_share(task):
    search, arguments, share = task
    return search(*arguments, share=share)


def longest_of(searches):
    """Runs each (search, arguments) over all processors and returns its (length, ends).

    The answer is the one a single process gives: the longest, and of equals the first found.
    """
    worker = multiprocessing.current_process().daemon
    processes = 1 if worker or not hasattr(os, "fork") else os.cpu_count() or 1
    shares = processes * 4 if processes > 1 else 1
    tasks = [(f, args, (n, shares)) for f, args in searches for n in range(shares)]
    if processes > 1:
        with multiprocessing.get_context("fork").Pool(processes) as pool:
            results = pool.map(run_share, tasks, chunksize=1)
    else:
        results = [run_share(task) for task in tasks]
    found = []
    for index in range(len(searches)):
        mine = results[index * shares : (index + 1) * shares]
        best, ends, _ = max(mine, key=lambda result: (result[0], -result[2]))
        found.append((best, ends))
    return found


def flood(solid, start):
    """Cells a body 5 studs wide can walk to, on a half-stud grid."""
    step, half = 0.5, 2.5
    min_x, max_x, min_z, max_z = -76, 74, -72, 72
    columns = int((max_x - min_x) / step)
    rows = int((max_z - min_z) / step)
    free = [[True] * rows for _ in range(columns)]
    for box in solid:
        if box.low[1] >= BODY_HEIGHT or box.high[1] <= 0:
            continue
        for i in range(columns):
            x = min_x + (i + 0.5) * step
            if not box.low[0] - half < x < box.high[0] + half:
                continue
            for k in range(rows):
                z = min_z + (k + 0.5) * step
                if box.low[2] - half < z < box.high[2] + half:
                    free[i][k] = False

    first = (int((start[0] - min_x) / step), int((start[1] - min_z) / step))
    seen = {first} if free[first[0]][first[1]] else set()
    queue = list(seen)
    escaped = False
    while queue:
        i, k = queue.pop()
        if i in (0, columns - 1) or k in (0, rows - 1):
            escaped = True
            continue
        for ni, nk in ((i + 1, k), (i - 1, k), (i, k + 1), (i, k - 1)):
            if free[ni][nk] and (ni, nk) not in seen:
                seen.add((ni, nk))
                queue.append((ni, nk))
    points = [(min_x + (i + 0.5) * step, min_z + (k + 0.5) * step) for i, k in seen]
    return points, escaped


def through_runs(solid, rect, y0, y1):
    """Stretches along a wall where nothing collides between y0 and y1, right through it."""
    axis = runs_along(rect)
    start, end = (rect[0], rect[1]) if axis == "x" else (rect[2], rect[3])
    low, high = (rect[2], rect[3]) if axis == "x" else (rect[0], rect[1])
    depths = frange(low, high, 0.5)
    heights = frange(y0, y1, 0.25)

    def blocked(t):
        for depth in depths:
            x, z = (t, depth) if axis == "x" else (depth, t)
            for y in heights:
                if any(box.contains(x, y, z) for box in solid):
                    return True
        return False

    runs = []
    for t in frange(start, end, 0.5):
        if blocked(t):
            continue
        if runs and abs(runs[-1][1] - (t - 0.25)) < EPS:
            runs[-1][1] = t + 0.25
        else:
            runs.append([t - 0.25, t + 0.25])
    return [(a, b) for a, b in runs]


def volume_inside(box, area):
    """How much of a part lies inside (x0, x1, y0, y1, z0, z1)."""
    total = 1
    for n in range(3):
        total *= max(0, min(box.high[n], area[2 * n + 1]) - max(box.low[n], area[2 * n]))
    return total


def whole_piers(walls):
    """Joins the stretches that a wall piece was split into, so that it is measured as one."""
    pieces = {}
    for box in walls:
        pieces.setdefault(re.sub(r"(_\d\d)[a-c]$", r"\1", box.name), []).append(box)
    whole = []
    for name, found in pieces.items():
        low = [min(b.low[n] for b in found) for n in range(3)]
        high = [max(b.high[n] for b in found) for n in range(3)]
        filled = sum(b.size[0] * b.size[1] * b.size[2] for b in found)
        if len(found) > 1 and abs(filled - math.prod(h - v for v, h in zip(low, high))) < EPS:
            joined = Span((low[0], high[0], low[1], high[1], low[2], high[2]))
            joined.name, joined.size = name, [h - v for v, h in zip(low, high)]
            whole.append(joined)
        else:
            whole += found
    return whole


def check_jambs(boxes, layout, fail):
    """Checks the collision beside every door, and returns the wall pieces that it stands in for."""
    walls = [b for b in boxes if b.group == "Walls"]
    collision = [b for b in boxes if b.group == "Collision"]
    colliding = [b for b in boxes if b.collides]
    jambs = []
    for wall, a, b in layout["doors"]:
        rect = layout["walls"][wall]
        axis = 0 if runs_along(rect) == "x" else 2
        for edge, into in ((a, -1), (b, 1)):
            pier = [
                p
                for p in walls
                if p.name.startswith(wall + "_")
                and p.low[1] < EPS
                and abs((p.high[axis] if into < 0 else p.low[axis]) - edge) < EPS
            ]
            if len(pier) != 1 or pier[0].collides:
                fail("the jamb at %g in %s still collides as a flat end" % (edge, wall))
            elif pier[0] not in jambs:
                jambs.append(pier[0])
        for box in colliding:
            if volume_inside(box, column(span(rect, a, b), 0, DOOR_HEIGHT)) > EPS:
                fail("%s narrows the doorway at %g to %g in %s" % (box.name, a, b, wall))

    for box in walls:
        if not box.collides:
            wall = box.name.rsplit("_", 1)[0]
            axis = 0 if runs_along(layout["walls"][wall]) == "x" else 2
            if box.size[axis] > JAMB_CHAMFER + EPS:
                fail("%s does not collide and is longer than JAMB_CHAMFER" % box.name)

    # What a body meets must be exactly: nothing outside the pier, and inside it each face cut back
    # at the door edge and sloping out to the full thickness.
    for pier in jambs:
        wall = pier.name.rsplit("_", 1)[0]
        axis, across = (0, 2) if runs_along(layout["walls"][wall]) == "x" else (2, 0)
        edges = [
            edge
            for name, a, b in layout["doors"]
            if name == wall
            for edge in (a, b)
            if min(abs(pier.low[axis] - edge), abs(pier.high[axis] - edge)) < EPS
        ]
        middle = pier.centre[across]
        near = [p for p in colliding if all(overlap(p, pier, n) > EPS for n in range(3))]
        wrong = None
        # Two doors on a narrow pier share it.
        whole = next(
            w for w in whole_piers(walls) if all(overlap(w, pier, n) > EPS for n in range(3))
        )
        ends = [
            edge
            for name, a, b in layout["doors"]
            if name == wall
            for edge in (a, b)
            if min(abs(whole.low[axis] - edge), abs(whole.high[axis] - edge)) < EPS
        ]
        length = min(JAMB_CHAMFER, whole.size[axis] / len(ends))
        if abs(pier.size[axis] - length) > EPS:
            fail("%s is %g long, not %g" % (pier.name, pier.size[axis], length))
        full = pier.size[across] / 2
        for t in frange(pier.low[axis], pier.high[axis], 0.25):
            short = max(0, length - min(abs(t - edge) for edge in edges))
            half = full - JAMB_DEPTH / JAMB_CHAMFER * short
            for step in range(20):
                depth = -0.967 + step * 0.1
                for y in (0.1, 2.6, 5.1, 9.1, 13.9):
                    point = [0, y, 0]
                    point[axis], point[across] = t, middle + depth
                    if any(p.contains(*point) for p in near) != (abs(depth) < half):
                        wrong = wrong or tuple(point)
        if wrong:
            fail("the collision of %s is not the jamb slope at (%g, %g, %g)" % ((pier.name,) + wrong))

    for i, box in enumerate(collision):
        if not any(
            all(box.low[n] > p.low[n] - EPS and box.high[n] < p.high[n] + EPS for n in range(3))
            for p in jambs
        ):
            fail("%s sticks out of its pier" % box.name)
        if not box.collides or box.transparency != 1:
            fail("%s must collide and be invisible" % box.name)
        if box.props.get("CanQuery") is not False or box.props.get("CanTouch") is not False:
            fail("%s must not be queried or touched" % box.name)
        if box.props.get("CustomPhysicalProperties") != SLIPPERY:
            fail("%s is not frictionless" % box.name)
        for other in collision[i + 1 :] + [p for p in colliding if p.group != "Collision"]:
            if all(overlap(box, other, n) > EPS for n in range(3)):
                fail("%s overlaps %s" % (box.name, other.name))
    return jambs


def check_gaps(boxes, layout, config, fail):
    colliding = [b for b in boxes if b.collides]
    solid = [b for b in boxes if b.group in ("Walls", "Lockers", "Tables", "Windows", "Roof")]
    physical = solid + [b for b in boxes if b.group == "Collision"]
    height = config["gap_height"]

    if len(layout["gaps"]) != GAP_COUNT:
        fail("there are %d low gaps, not %d" % (len(layout["gaps"]), GAP_COUNT))

    # Find the holes in the parts themselves: clear at floor level but not as tall as a doorway.
    lines = dict(layout["walls"], LockerDivider=DIVIDER)
    found = set()
    for wall, rect in lines.items():
        near = [b for b in solid if volume_inside(b, column(rect)) > EPS]
        doors = through_runs(near, rect, 0, DOOR_HEIGHT)
        for a, b in through_runs(near, rect, 0, height):
            if not any(da <= a and b <= db for da, db in doors):
                found.add((wall, a, b))
    wanted = {(wall, a, b) for _, wall, a, b in layout["gaps"]}
    for wall, a, b in sorted(found - wanted):
        fail("there is a hole %g to %g in %s that is not a listed low gap" % (a, b, wall))
    for wall, a, b in sorted(wanted - found):
        fail("the low gap %g to %g in %s is not clear at exactly that width" % (a, b, wall))

    for gap in layout["gaps"]:
        name, wall, a, b = gap
        rect = gap_rect(layout, gap)
        if b - a not in GAP_WIDTHS:
            fail("%s is %g wide" % (name, b - a))

        # Nothing in the hole, which also means no lip on the floor.
        hole = column(rect, 0, height)
        for box in physical:
            if volume_inside(box, hole) > EPS:
                fail("%s is blocked below %g by %s" % (name, height, box.name))
        # Filled from the top of the hole to the roof.
        above = column(rect, height, WALL_HEIGHT)
        filled = sum(volume_inside(box, above) for box in solid)
        full = (rect[1] - rect[0]) * (WALL_HEIGHT - height) * (rect[3] - rect[2])
        if abs(filled - full) > EPS:
            fail("%s does not have solid cover above it" % name)

        x0, x1, z0, z1 = rect
        if runs_along(wall_rect(layout, wall)) == "x":
            sides = ((x0, x1, z0 - GAP_RUN_UP, z0), (x0, x1, z1, z1 + GAP_RUN_UP))
        else:
            sides = ((x0 - GAP_RUN_UP, x0, z0, z1), (x1, x1 + GAP_RUN_UP, z0, z1))
        for side in sides:
            lane = column(side, 0, BODY_HEIGHT)
            for box in boxes:
                spot = any(t in box.tags for t in ("StudentSpawn", "ChaserSpawn", "TaskSpot"))
                flat = column((box.low[0], box.high[0], box.low[2], box.high[2]), 0, BODY_HEIGHT)
                blocks = box in physical and volume_inside(box, lane) > EPS
                if blocks or (spot and volume_inside(Span(flat), lane) > EPS):
                    fail("%s is in the %g stud run-up to %s" % (box.name, GAP_RUN_UP, name))

        strips = [p for p in boxes if p.name.startswith("GapStrip_%s_" % name)]
        axis = 0 if runs_along(wall_rect(layout, wall)) == "x" else 2
        if len(strips) != 2 or any(
            p.collides
            or abs(p.low[1] - height - INSET) > EPS
            or abs(p.low[axis] - a - INSET) > EPS
            or abs(p.high[axis] - b + INSET) > EPS
            for p in strips
        ):
            fail("%s does not have a yellow strip on both faces" % name)
        # The dark surround: along the top and down both ends of each strip.
        dark = [round(c / 255, 6) for c in EDGE_COLOUR]
        for strip in strips:
            across = 2 - axis
            edges = [
                p
                for p in boxes
                if p.name.startswith("GapEdge_%s_" % name)
                and abs(p.centre[across] - strip.centre[across]) < EPS
                and p.props.get("Color") == dark
                and not p.collides
            ]
            beside = [(a - GAP_EDGE / 2, 3.75), (b + GAP_EDGE / 2, 3.75)]
            beside += [(t, STRIP_TOP + GAP_EDGE / 2) for t in frange(a, b, 0.5)]
            for t, y in beside:
                point = [0, y, 0]
                point[axis], point[across] = t, strip.centre[across]
                if not any(p.contains(*point) for p in edges):
                    fail("%s does not have a dark edge round its strip" % name)
                    break


def check_parts(boxes, layout, config):
    """Returns (failures, measurements)."""
    failures = []
    fail = failures.append

    def group(*names):
        return [b for b in boxes if b.group in names]

    solid = group("Walls", "Lockers", "Tables", "Windows", "Roof")
    colliding = [b for b in boxes if b.collides]
    physical = solid + group("Collision")
    walls = group("Walls")

    for box in boxes:
        if box.props.get("Anchored") is not True:
            fail("%s is not anchored" % box.name)
    jambs = check_jambs(boxes, layout, fail)
    for box in solid:
        if not box.collides and box not in jambs:
            fail("%s does not collide" % box.name)
        # Vision and grab rays must stop at what can be seen.
        if box.props.get("CanQuery") is False:
            fail("%s is ignored by rays" % box.name)
    for box in boxes:
        if box.group != "Collision" and box.rotation != [[1, 0, 0], [0, 1, 0], [0, 0, 1]]:
            fail("%s is rotated; only collision parts may be" % box.name)
    for box in group("Colours", "Markers"):
        if any(box.props.get(key) is not False for key in ("CanCollide", "CanQuery", "CanTouch")):
            fail("%s must not collide, be queried or be touched" % box.name)
    for box in group("Markers"):
        if box.transparency != 1:
            fail("%s is visible" % box.name)

    # Overlaps and hairline gaps between solid parts.
    for i, a in enumerate(solid):
        for b in solid[i + 1 :]:
            amounts = [overlap(a, b, axis) for axis in range(3)]
            if all(v > EPS for v in amounts):
                fail("%s overlaps %s" % (a.name, b.name))
            for axis in range(3):
                others = [amounts[n] for n in range(3) if n != axis]
                if -1 < amounts[axis] < -EPS and all(v > EPS for v in others):
                    fail("%s and %s leave a %.3f gap" % (a.name, b.name, -amounts[axis]))

    # Faces that point the same way in the same plane flicker where they overlap.
    visible = [b for b in boxes if b.transparency < 1]
    for i, a in enumerate(visible):
        for b in visible[i + 1 :]:
            for axis in range(3):
                others = [n for n in range(3) if n != axis]
                if not all(overlap(a, b, n) > EPS for n in others):
                    continue
                if abs(a.low[axis] - b.low[axis]) < EPS or abs(a.high[axis] - b.high[axis]) < EPS:
                    fail("%s and %s have overlapping faces" % (a.name, b.name))

    # Every wall is filled from floor to roof, apart from its doors and low gaps. So are the
    # backing walls behind the lockers and the locker room divider.
    filled = group("Walls", "Lockers", "Windows")
    lines = dict(layout["walls"], LockerDivider=DIVIDER)
    for index, bank in enumerate(layout["banks"], 1):
        lines["Backing_%s%d" % (bank[0], index)] = bank[4]
    for name, rect in lines.items():
        holes = [
            column(span(rect, a, b), 0, DOOR_HEIGHT) for w, a, b in layout["doors"] if w == name
        ]
        holes += [
            column(span(rect, a, b), 0, config["gap_height"])
            for _, w, a, b in layout["gaps"]
            if w == name
        ]
        area = column(rect)
        near = [
            p
            for p in filled
            if all(min(p.high[n], area[2 * n + 1]) - max(p.low[n], area[2 * n]) > EPS for n in (0, 1, 2))
        ]
        cuts = []
        for n in range(3):
            values = {area[2 * n], area[2 * n + 1]}
            for low, high in [(p.low[n], p.high[n]) for p in near] + [
                (h[2 * n], h[2 * n + 1]) for h in holes
            ]:
                values.update(v for v in (low, high) if area[2 * n] < v < area[2 * n + 1])
            cuts.append(sorted(values))
        missing = []
        for x0, x1 in zip(cuts[0], cuts[0][1:]):
            for y0, y1 in zip(cuts[1], cuts[1][1:]):
                for z0, z1 in zip(cuts[2], cuts[2][1:]):
                    m = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
                    hole = any(
                        all(h[2 * n] < m[n] < h[2 * n + 1] for n in range(3)) for h in holes
                    )
                    if not hole and not any(p.contains(*m) for p in near) and min(
                        x1 - x0, y1 - y0, z1 - z0
                    ) > EPS:
                        missing.append(m)
        if missing:
            fail("wall %s has a hole near (%g, %g, %g)" % ((name,) + missing[0]))

    piers = whole_piers(walls)
    narrowest = min(min(b.size[0], b.size[2]) for b in piers)
    for box in piers:
        if min(box.size[0], box.size[2]) < 2 - EPS:
            fail("%s is under 2 studs thick" % box.name)

    # Halls: nothing sticks into them, and every face sits exactly half the width from the middle,
    # including at locker banks and above doorways.
    for hall, (rect, width, colour) in HALLS.items():
        x0, x1, z0, z1 = rect
        across = z1 - z0 if hall in ("N", "S") else x1 - x0
        if across != width:
            fail("hall %s is %g wide, not %g" % (hall, across, width))
        for box in physical:
            if (
                min(box.high[0], x1) - max(box.low[0], x0) > EPS
                and min(box.high[2], z1) - max(box.low[2], z0) > EPS
                and box.low[1] < WALL_HEIGHT - EPS
            ):
                fail("%s sticks into hall %s" % (box.name, hall))
        bands = [b for b in group("Colours") if b.name.startswith("Band_%s_" % hall)]
        wanted = [round(c / 255, 6) for c in colour]
        if not bands or any(b.props.get("Color") != wanted for b in bands):
            fail("hall %s does not have bands of its own colour" % hall)

    for hall, axis, plane, start, end, into, wall in HALL_FACES:
        reach = HALLS[hall][1] / 2
        middle = plane + into * reach
        doors = [(a, b) for w, a, b in layout["doors"] if w == wall]
        gaps = [(a, b) for _, w, a, b in layout["gaps"] if w == wall]
        bad = None
        for y in (1, 5, 12):
            for t in frange(start, end, 0.5):
                if y < DOOR_HEIGHT and any(a < t < b for a, b in doors):
                    continue
                if y < config["gap_height"] and any(a < t < b for a, b in gaps):
                    continue
                depth = plane - into * 0.01
                x, z = (t, depth) if axis == "x" else (depth, t)
                front = plane + into * 0.01
                fx, fz = (t, front) if axis == "x" else (front, t)
                behind = any(b.contains(x, y, z) for b in solid)
                ahead = any(b.contains(fx, y, fz) for b in solid)
                if (not behind or ahead) and bad is None:
                    bad = (t, y)
        if bad:
            fail(
                "hall %s face at %s=%g has a lip or recess near %g, height %g (middle %g)"
                % (hall, "z" if axis == "x" else "x", plane, bad[0], bad[1], middle)
            )

    # Openings must be whole and apart.
    cut = [("door", w, a, b, DOOR_WIDTH) for w, a, b in layout["doors"]]
    cut += [("window", w, a, b, WINDOW_WIDTH) for w, a, b in layout["windows"]]
    cut += [("low gap", w, a, b, b - a) for _, w, a, b in layout["gaps"]]
    cut += [("locker bank", w, a, b, BANK_LENGTH) for _, w, a, b, _ in layout["banks"]]
    for i, (kind, wall, a, b, length) in enumerate(cut):
        if b - a != length:
            fail("%s in %s is %g long, not %g" % (kind, wall, b - a, length))
        for other_kind, other_wall, c, d, _ in cut[i + 1 :]:
            if wall == other_wall and min(b, d) > max(a, c):
                fail("%s and %s overlap in %s" % (kind, other_kind, wall))

    doors, gaps = room_exits(solid, config)
    for room, found in doors.items():
        if len(found) != 2 or any(abs(b - a - DOOR_WIDTH) > EPS for _, a, b in found):
            fail("room %s needs 2 doorways 10 wide, found %s" % (room, found))

    panes = group("Windows")
    for room, (x0, x1, z0, z1) in ROOMS.items():
        count = sum(
            1
            for p in panes
            if min(p.high[0], x1 + 2) - max(p.low[0], x0 - 2) > EPS
            and min(p.high[2], z1 + 2) - max(p.low[2], z0 - 2) > EPS
        )
        wanted = 1 if room in CLASSROOMS else 0
        if count != wanted:
            fail("room %s has %d windows, not %d" % (room, count, wanted))

    # Low gaps. They are never ways out: the doorway count above is the same as without them.
    for room, found in gaps.items():
        wanted = 2 if room in ("A", "B") else 0
        if len(found) != wanted:
            fail("room %s has %d crawl gaps in its walls, not %d" % (room, len(found), wanted))
    check_gaps(boxes, layout, config, fail)

    # Markers.
    tagged = {}
    for box in boxes:
        for tag in box.tags:
            tagged.setdefault(tag, []).append(box)
    for tag, count in (("StudentSpawn", 6), ("ChaserSpawn", 1), ("TaskSpot", 12), ("Locker", 8)):
        if len(tagged.get(tag, [])) != count:
            fail("%d parts are tagged %s, not %d" % (len(tagged.get(tag, [])), tag, count))
    students = tagged.get("StudentSpawn", [])
    for box in students:
        if box.class_name != "SpawnLocation" or box.props.get("Neutral") is not True:
            fail("%s is not a neutral SpawnLocation" % box.name)
        if box.props.get("Duration") != 0:
            fail("%s gives a forcefield" % box.name)
    for i, a in enumerate(students):
        for b in students[i + 1 :]:
            apart = math.hypot(max(0, -overlap(a, b, 0)), max(0, -overlap(a, b, 2)))
            if apart < 4 - EPS:
                fail("%s and %s are %g apart, under 4" % (a.name, b.name, apart))

    distances = []
    opaque = [b for b in solid if b.transparency == 0]
    for chaser in tagged.get("ChaserSpawn", []):
        for student in students:
            ax, az = student.centre[0], student.centre[2]
            bx, bz = chaser.centre[0], chaser.centre[2]
            distance = math.hypot(bx - ax, bz - az)
            distances.append(distance)
            for least in (80, config["chaser_distance"]):
                if distance < least:
                    fail(
                        "%s is %.1f from the chaser, under %g" % (student.name, distance, least)
                    )
                    break
            eye = config["eye_height"]
            steps = int(distance * 4) + 1
            if not any(
                b.contains(ax + (bx - ax) * n / steps, eye, az + (bz - az) * n / steps)
                for n in range(steps + 1)
                for b in opaque
            ):
                fail("%s can see the chaser spawn: no wall between them" % student.name)

    scenery = [b for b in solid if b.group != "Roof"]
    eye, slide_eye = config["eye_height"], config["slide_eye_height"]
    plugs = [Span(column(gap_rect(layout, g), 0, config["gap_height"])) for g in layout["gaps"]]
    searches = [
        (longest_sight_line, (scenery, layout, eye)),
        (longest_downward_line, (scenery, layout, eye)),
        (longest_sight_line, (scenery, layout, slide_eye)),
        (longest_downward_line, (scenery + plugs, layout, eye)),
        (longest_sight_line, (scenery + plugs, layout, slide_eye)),
    ]
    found = longest_of(searches)
    (level, level_ends), (down, down_ends), (slide, slide_ends) = found[:3]
    (shut_down, shut_down_ends), (shut_slide, shut_slide_ends) = found[3:]
    for label, length, ends, limit in (
        ("standing sight line", level, level_ends, SIGHT_LIMIT),
        ("standing view looking down", down, down_ends, DOWNWARD_SIGHT_LIMIT),
        ("sliding sight line", slide, slide_ends, SLIDE_SIGHT_LIMIT),
        ("standing view with the gaps closed", shut_down, shut_down_ends, SIGHT_LIMIT),
        ("sliding view with the gaps closed", shut_slide, shut_slide_ends, SIGHT_LIMIT),
    ):
        if length > limit:
            fail("a %s is %.2f long, over %g: %s" % (label, length, limit, ends))

    if students:
        reached, escaped = flood(colliding, (students[0].centre[0], students[0].centre[2]))
        if escaped:
            fail("the map is open to the outside")
        areas = [("room " + k, r) for k, r in ROOMS.items()]
        areas += [("hall " + k, h[0]) for k, h in HALLS.items()]
        for label, (x0, x1, z0, z1) in areas:
            if not any(x0 < x < x1 and z0 < z < z1 for x, z in reached):
                fail("a 5-wide body cannot reach %s" % label)
        for box in tagged.get("TaskSpot", []) + tagged.get("Locker", []):
            x, z = box.centre[0], box.centre[2]
            if not any(math.hypot(px - x, pz - z) <= 6 for px, pz in reached):
                fail("a 5-wide body cannot get within 6 studs of %s" % box.name)

    measures = {
        "longest standing sight line": "%.2f studs level, %.2f looking down" % (level, down),
        "longest sliding sight line": "%.2f studs" % slide,
        "longest with the gaps closed": "%.2f studs standing, %.2f sliding"
        % (shut_down, shut_slide),
        "student to chaser": "%.2f to %.2f studs" % (min(distances), max(distances))
        if distances
        else "no spawns",
        "narrowest wall": "%g studs" % narrowest,
        "parts": "%d (%s)"
        % (len(boxes), ", ".join("%s %d" % (name, len(group(name))) for name in FILES)),
    }
    return failures, measures


# ---------------------------------------------------------------------------
# Picture

SCALE = 7
LEFT, TOP = 30, 60
MIN_X, MIN_Z = -74, -70
PLAN_WIDTH, PLAN_HEIGHT = 146 * SCALE, 140 * SCALE
LEGEND_X = LEFT + PLAN_WIDTH + 25


def sx(x):
    return LEFT + (x - MIN_X) * SCALE


def sz(z):
    return TOP + (z - MIN_Z) * SCALE


def hex_colour(rgb):
    return "#%02x%02x%02x" % tuple(rgb)


class Picture:
    def __init__(self):
        self.items = []
        self.labels = []

    def rect(self, rect, fill, extra=""):
        x0, x1, z0, z1 = rect
        self.items.append(
            '<rect x="%g" y="%g" width="%g" height="%g" fill="%s" %s/>'
            % (
                number(sx(x0)),
                number(sz(z0)),
                number((x1 - x0) * SCALE),
                number((z1 - z0) * SCALE),
                fill,
                extra,
            )
        )

    def raw(self, text):
        self.items.append(text)

    def text(self, x, y, value, size=12, anchor="middle", bold=False):
        """x and y are picture pixels; y is the middle of the line."""
        width = len(value) * size * (0.62 if bold else 0.56)
        left = x - {"middle": width / 2, "start": 0, "end": width}[anchor]
        self.labels.append((value, (left, left + width, y - size / 2, y + size / 2)))
        self.items.append(
            '<text x="%g" y="%g" font-size="%d" text-anchor="%s"%s>%s</text>'
            % (
                number(x),
                number(y + size * 0.35),
                size,
                anchor,
                ' font-weight="bold"' if bold else "",
                value.replace("&", "&amp;").replace("<", "&lt;"),
            )
        )

    def collisions(self):
        found = []
        for i, (a, p) in enumerate(self.labels):
            for b, q in self.labels[i + 1 :]:
                if p[0] < q[1] and q[0] < p[1] and p[2] < q[3] and q[2] < p[3]:
                    found.append("labels '%s' and '%s' overlap" % (a, b))
        return found

    def spot(self, x, y, value):
        """A numbered juke spot."""
        self.raw('<circle cx="%g" cy="%g" r="11" fill="#cc0077"/>' % (number(x), number(y)))
        self.raw('<g fill="#ffffff">')
        self.text(x, y, value, 13, bold=True)
        self.raw("</g>")

    def arrow(self, x1, y1, x2, y2):
        """A line with a head at each end. Heads are plain shapes, so every viewer draws them."""
        self.raw(
            '<line x1="%g" y1="%g" x2="%g" y2="%g" stroke="#000000" stroke-width="2.5"/>'
            % tuple(number(v) for v in (x1, y1, x2, y2))
        )
        length = math.hypot(x2 - x1, y2 - y1)
        dx, dy = (x2 - x1) / length, (y2 - y1) / length
        for x, y, way in ((x2, y2, 1), (x1, y1, -1)):
            bx, by = x - way * dx * 7, y - way * dy * 7
            points = (x, y, bx - dy * 5, by + dx * 5, bx + dy * 5, by - dx * 5)
            self.raw('<path d="M%g %g L%g %g L%g %g z"/>' % tuple(number(v) for v in points))

    def chaser(self, x, y):
        self.raw(
            '<path d="M%g %g l11 19 h-22 z" fill="#c00000" stroke="#000000"/>'
            % (number(x), number(y - 11))
        )

    def task(self, x, y):
        self.raw(
            '<path d="M%g %g l6 6 -6 6 -6 -6 z" fill="#ffffff" stroke="#000000" '
            'stroke-width="1.5"/>' % (number(x), number(y - 6))
        )

    def locker_marker(self, x, y):
        self.raw(
            '<circle cx="%g" cy="%g" r="4" fill="#000000" stroke="#ffffff"/>'
            % (number(x), number(y))
        )

    def exit(self, side, rect, a, b, label):
        """A double-headed arrow through a doorway, labelled on the far side from the room."""
        x0, x1, z0, z1 = rect
        middle = (a + b) / 2
        if side in ("west", "east"):
            face, out = (x0, -1) if side == "west" else (x1, 1)
            start, end = (sx(face - out * 3), sz(middle)), (sx(face + out * 5), sz(middle))
            at = (end[0] + out * 12, end[1])
        else:
            face, out = (z0, -1) if side == "north" else (z1, 1)
            start, end = (sx(middle), sz(face - out * 3)), (sx(middle), sz(face + out * 5))
            at = (end[0], end[1] + out * 9)
        self.arrow(*start, *end)
        self.text(at[0], at[1], label, 12, bold=True)


def draw(boxes, config):
    """The top-down picture, drawn from the generated parts."""
    picture = Picture()
    picture.text(LEFT, 22, "Small school: first chases", 22, "start", True)
    picture.text(LEFT, 45, "Top-down, north up. Each room has two ways out.", 13, "start")

    for hall, (rect, _, colour) in HALLS.items():
        picture.rect(rect, hex_colour(colour), 'fill-opacity="0.12"')
    for rect in ROOMS.values():
        picture.rect(rect, "#ffffff")

    def footprint(box):
        return (box.low[0], box.high[0], box.low[2], box.high[2])

    eye = config["eye_height"]
    for box in boxes:
        if box.group == "Walls" and box.low[1] < eye < box.high[1]:
            picture.rect(footprint(box), "#444444")
    for box in boxes:
        if box.group == "Windows":
            picture.rect(footprint(box), "#8fd3ff", 'stroke="#005a8c" stroke-width="1.5"')
        elif box.group == "Tables":
            picture.rect(footprint(box), "#b08d63", 'stroke="#5c452b"')
        elif box.group == "Lockers":
            colour = [round(c * 255) for c in box.props["Color"]]
            picture.rect(footprint(box), hex_colour(colour), 'stroke="#000000" stroke-width="1.5"')
    for box in boxes:
        if box.name.startswith("Band_"):
            colour = [round(c * 255) for c in box.props["Color"]]
            x0, x1, z0, z1 = footprint(box)
            # Drawn wider than the part, on the hall side, so that it can be seen.
            face = next(f for f in HALL_FACES if box.name.startswith("Band_%s_%s_" % (f[0], f[6])))
            plane, into = face[2], face[5]
            low, high = sorted((plane, plane + into * 0.8))
            if face[1] == "x":
                z0, z1 = low, high
            else:
                x0, x1 = low, high
            picture.rect((x0, x1, z0, z1), hex_colour(colour))

    gaps = {}
    for box in boxes:
        if box.name.startswith("GapStrip_"):
            gaps.setdefault(box.name.split("_")[1], []).append(box)
    drawn = {}
    for name, strips in sorted(gaps.items()):
        first, second = strips
        if first.size[0] > first.size[2]:  # The wall runs along X.
            rect = (first.low[0], first.high[0], first.centre[2], second.centre[2])
        else:
            rect = (first.centre[0], second.centre[0], first.low[2], first.high[2])
        picture.rect(rect, hex_colour(STRIP_COLOUR), 'stroke="#000000" stroke-dasharray="4 2"')
        drawn[name] = rect

    for box in boxes:
        x, y = sx(box.centre[0]), sz(box.centre[2])
        if "StudentSpawn" in box.tags:
            picture.rect(footprint(box), "#1a4fd0", 'stroke="#000000"')
        elif "ChaserSpawn" in box.tags:
            picture.chaser(x, y)
        elif "TaskSpot" in box.tags:
            picture.task(x, y)
        elif "Locker" in box.tags:
            picture.locker_marker(x, y)

    seen = [b for b in boxes if b.group in ("Walls", "Lockers", "Tables", "Windows")]
    doors, _ = room_exits(seen, config)
    for room, found in doors.items():
        for index, (side, a, b) in enumerate(found, 1):
            picture.exit(side, ROOMS[room], a, b, "%s%d" % (room, index))

    # Names.
    for room, x, z in (
        ("A", -36, 13),
        ("B", -8, 13),
        ("C", -26, 53),
        ("D", -26, -53),
        ("L", 56, 16),
    ):
        name = "Locker area" if room == "L" else "Classroom " + room
        picture.text(sx(x), sz(z), name, 14, bold=True)
    for hall, x, z in (("N", -26, -38), ("S", -26, 40), ("E", 18, 28), ("W", -60, 2)):
        label = "%s HALL" % HALL_NAMES[hall].upper()
        detail = "%s, %d wide" % (COLOUR_NAMES[hall], HALLS[hall][1])
        picture.text(sx(x), sz(z) - 9, label, 14, bold=True)
        picture.text(sx(x), sz(z) + 9, detail, 12)
    # Each gap is named on one side and marked as a juke spot on the other.
    for name, (x0, x1, z0, z1) in drawn.items():
        x, z = (x0 + x1) / 2, (z0 + z1) / 2
        if x1 - x0 > z1 - z0:
            picture.text(sx(x0 - 2), sz(z1 + 3.5), name, 12, bold=True)
            picture.spot(sx(x), sz(z1 + 3.5), "1")
        else:
            picture.text(sx(x0 - 3), sz(z), name, 12, bold=True)
            picture.spot(sx(x1 + 3), sz(z), "1")
    picture.text(sx(-62), sz(37), "chaser", 12, bold=True)
    picture.text(sx(56), sz(6), "students", 12, bold=True)

    # Juke spots.
    for label, x, z in (
        ("2", 36, 2),
        ("2", 48, 2),
        ("3", -46, 3.5),
        ("3", 2, -4.5),
        ("3", -26, 61),
        ("3", -26, -61),
        ("4", -36, -8),
        ("4", -8, -8),
        ("5", -60, -38),
        ("5", 18, -38),
        ("5", -56, 36),
        ("5", 18, 40),
    ):
        picture.spot(sx(x), sz(z), label)

    # North arrow and scale bar.
    nx, ny = sx(60), sz(-60)
    picture.raw(
        '<path d="M%g %g l10 24 -10 -7 -10 7 z" fill="#000000"/>' % (number(nx), number(ny - 20))
    )
    picture.text(nx, ny + 16, "North", 13, bold=True)
    bar_x, bar_y = sx(28), sz(62)
    for i in range(4):
        picture.raw(
            '<rect x="%g" y="%g" width="%g" height="7" fill="%s" stroke="#000000"/>'
            % (
                number(bar_x + i * 10 * SCALE),
                number(bar_y),
                10 * SCALE,
                "#000000" if i % 2 == 0 else "#ffffff",
            )
        )
    for i in (0, 20, 40):
        picture.text(bar_x + i * SCALE, bar_y + 18, str(i), 11)
    picture.text(bar_x + 20 * SCALE, bar_y - 10, "scale in studs", 12)

    legend(picture)

    width, height = LEGEND_X + 330, TOP + PLAN_HEIGHT + 15
    head = (
        '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" '
        'font-family="Arial, Helvetica, sans-serif">\n' % (width, height, width, height)
        + "<!-- Generated by tools/map/build_map.py. Do not edit. -->\n"
        + '<rect width="%d" height="%d" fill="#f4f2ee"/>\n' % (width, height)
    )
    return head + "\n".join(picture.items) + "\n</svg>\n", picture.collisions()


def legend(picture):
    x = LEGEND_X
    y = TOP + 10

    def heading(value):
        nonlocal y
        picture.text(x, y, value, 15, "start", True)
        y += 26

    def row(symbol, value):
        nonlocal y
        symbol(x + 14, y)
        picture.text(x + 34, y, value, 12, "start")
        y += 24

    def swatch(fill, extra='stroke="#000000"'):
        def paint(cx, cy):
            picture.raw(
                '<rect x="%g" y="%g" width="24" height="14" fill="%s" %s/>'
                % (number(cx - 12), number(cy - 7), fill, extra)
            )

        return paint

    def arrow(cx, cy):
        picture.arrow(cx - 12, cy, cx + 12, cy)

    def juke(value):
        return lambda cx, cy: picture.spot(cx, cy, value)

    heading("Key")
    row(swatch("#444444"), "Wall")
    row(arrow, "Way out: doorway, 10 wide (A1, A2...)")
    row(swatch("#8fd3ff", 'stroke="#005a8c"'), "Window: see through, not walk")
    row(
        swatch(hex_colour(STRIP_COLOUR), 'stroke="#000000" stroke-dasharray="4 2"'),
        "Low gaps G1 to G4: need sliding,",
    )
    picture.text(x + 34, y - 9, "which is not built yet", 12, "start")
    y += 12
    row(swatch("#b08d63"), "Table")
    row(swatch(hex_colour(LOCKER_COLOUR)), "Lockers (in halls: hall colour)")
    row(picture.locker_marker, "Locker task point")
    row(picture.task, "Task spot")
    row(swatch("#1a4fd0"), "Student spawn")
    row(picture.chaser, "Chaser spawn (faces north)")
    y += 14
    heading("Hall colour bands")
    for hall, (_, _, colour) in HALLS.items():
        row(
            swatch(hex_colour(colour)),
            "%s hall: %s" % (HALL_NAMES[hall], COLOUR_NAMES[hall]),
        )
    y += 14
    heading("Juke spots")
    row(juke("1"), "Slide through a low gap")
    row(juke("2"), "Around the locker room divider")
    row(juke("3"), "In one doorway, out the other")
    row(juke("4"), "Around the table pairs")
    row(juke("5"), "Hallway corners")


# ---------------------------------------------------------------------------


def generate(layout=None, config=None):
    """Returns ({path: text}, failures, measurements)."""
    layout = layout or default_layout()
    config = config or read_config()
    models = build_models(layout, config)
    boxes = parse_models(models)
    failures, measures = check_parts(boxes, layout, config)
    svg, collisions = draw(boxes, config)
    outputs = {MAP_DIR / (name + ".model.json"): text for name, text in models.items()}
    outputs[SVG_PATH] = svg
    return outputs, failures + collisions, measures


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    checking = bool(arguments)
    outputs, failures, measures = generate()
    for name, value in measures.items():
        print("%s: %s" % (name, value))

    # Anything else in map/ would be built into the game without being checked.
    if MAP_DIR.is_dir():
        for path in sorted(MAP_DIR.iterdir()):
            if path not in outputs:
                failures.append("%s was not generated by this script" % path.relative_to(ROOT))

    if checking:
        for path, text in outputs.items():
            if not path.is_file() or path.read_bytes() != text.encode("utf-8"):
                failures.append(
                    "%s is stale: run python3 tools/map/build_map.py" % path.relative_to(ROOT)
                )

    if failures:
        for failure in failures:
            print("FAIL: %s" % failure, file=sys.stderr)
        return 1
    if not checking:
        for path, text in outputs.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text.encode("utf-8"))
    print("All map checks passed." if checking else "All map checks passed. Wrote the map.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
