#!/usr/bin/env python3
"""Generates the school map, its top-down picture and the minimap's copy of it, and checks the
generated parts.

Usage: python3 tools/map/build_map.py          check, then write map/, docs/maps/ and SchoolMap.luau
       python3 tools/map/build_map.py --check  check, and fail if the committed files are stale

Coordinates are studs: X east, Z south (north is -Z). Rectangles are (x0, x1, z0, z1) and boxes
are (x0, x1, y0, y1, z0, z1). The floor is y = 0. Edit the layout below and run this again; never
edit the output by hand.
"""

import heapq
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MAP_DIR = ROOT / "map"
SVG_PATH = ROOT / "docs" / "maps" / "school.svg"
CONFIG_PATH = ROOT / "src" / "shared" / "GameConfig.luau"
SCHOOL_MAP_PATH = ROOT / "src" / "client" / "SchoolMap.luau"

# ---------------------------------------------------------------------------
# Layout: everything about the school is here, down to the "Parts" heading.

# Flat colours. An area with a colour gets a band of it on its walls, and its lockers match.
COLOURS = {
    "blue": (0, 114, 178),
    "orange": (213, 94, 0),
    "yellow": (240, 228, 66),
    "green": (0, 158, 115),
    "navy": (35, 50, 120),
    "brown": (140, 86, 48),
    "lime": (140, 200, 40),
    "pink": (220, 110, 170),
    "purple": (125, 75, 170),
    "sky": (86, 180, 233),
    "grey": (105, 105, 115),
    "olive": (128, 128, 0),
    "red": (180, 40, 40),
}

# name: (name on the picture, text of the sign over its doorways or None, "hall" or "room",
# colour or None, where the picture writes the name, [interior rectangles])
AREAS = {
    # 7th grade wing (the first small school)
    "7N": ("7th grade north hall", None, "hall", "blue", (-26, -40), [(-68, 28, -48, -28)]),
    "7E": ("7th east hall", None, "hall", "orange", (18, 26), [(8, 28, -28, 32)]),
    "7S": ("7th grade south hall", None, "hall", "yellow", (-8, 38), [(-68, 28, 32, 48)]),
    "7W": ("7th west hall", None, "hall", "green", (-60, 2), [(-68, -52, -28, 32)]),
    "A": ("Classroom A", "CLASSROOM A", "room", None, (-36, 22), [(-50, -23, -26, 30)]),
    "B": ("Classroom B", "CLASSROOM B", "room", None, (-8, 22), [(-21, 6, -26, 30)]),
    "C": ("Classroom C", "CLASSROOM C", "room", None, (-31, 60), [(-50, -12, 50, 64)]),
    "D": ("Classroom D", "CLASSROOM D", "room", None, (-26, -71), [(-46, -6, -66, -50)]),
    "L": ("Locker area", "LOCKERS", "room", None, (49, 21), [(30, 68, -20, 24)]),
    # Front of the school
    "Lobby": ("Lobby", "LOBBY", "room", "navy", (100, -6), [(70, 110, -16, 24)]),
    "FrontOffice": (
        "Front office",
        "FRONT OFFICE",
        "room",
        "navy",
        (131, -13),
        [(112, 142, -16, 24)],
    ),
    "Principal": ("Principal", "PRINCIPAL", "room", "navy", (159, 6), [(144, 174, -16, 24)]),
    "LinkN": ("North link", None, "hall", "brown", (100, 38), [(90, 110, 26, 54)]),
    # Centre
    "Main": (
        "Main hall",
        None,
        "hall",
        "brown",
        (122, 64),
        [(56, 152, 56, 76), (56, 152, 132, 152), (56, 76, 76, 132), (132, 152, 76, 132)],
    ),
    "Library": ("Library", "LIBRARY", "room", "lime", (104, 120), [(78, 130, 78, 130)]),
    # 6th grade wing
    "6": (
        "6th grade halls",
        None,
        "hall",
        "pink",
        (224, -38),
        [(176, 272, -48, -28), (176, 272, 28, 48), (176, 196, -28, 28), (252, 272, -28, 28)],
    ),
    "E": ("Classroom E", "CLASSROOM E", "room", None, (210, 9), [(198, 223, -26, 26)]),
    "F": ("Classroom F", "CLASSROOM F", "room", None, (237, 9), [(225, 250, -26, 26)]),
    # 8th grade wing
    "8": (
        "8th grade halls",
        None,
        "hall",
        "sky",
        (224, 258),
        [(176, 272, 172, 192), (176, 272, 248, 268), (176, 196, 192, 248), (252, 272, 192, 248)],
    ),
    "G": ("Classroom G", "CLASSROOM G", "room", None, (210, 233), [(198, 223, 194, 246)]),
    "H": ("Science lab", "SCIENCE LAB", "room", None, (237, 214), [(225, 250, 194, 246)]),
    # West and south
    "WestHall": (
        "West hall",
        None,
        "hall",
        "grey",
        (0, 90),
        [(-10, 0, 50, 52), (-10, 10, 52, 124), (10, 54, 104, 124)],
    ),
    "Gym": ("Gymnasium", "GYM", "room", "purple", (-37, 74), [(-60, -14, 70, 128)]),
    "SouthHall": (
        "South hall",
        None,
        "hall",
        "olive",
        (66, 190),
        [(-40, 52, 132, 148), (32, 52, 148, 200), (52, 102, 180, 200), (102, 122, 154, 222)],
    ),
    "Link8W": ("8th west link", None, "hall", "olive", (149, 213), [(124, 174, 206, 220)]),
    # East
    "EastHall": (
        "East hall",
        None,
        "hall",
        "red",
        (202, 64),
        [(160, 244, 54, 74), (160, 176, 74, 150), (176, 244, 134, 150)],
    ),
    "Link8N": ("8th north link", None, "hall", "red", (236, 159), [(226, 246, 152, 170)]),
    "Cafeteria": ("Cafeteria", "CAFETERIA", "room", "red", (200, 122), [(178, 236, 76, 132)]),
}
CLASSROOMS = ("A", "B", "C", "D", "E", "F", "G", "H")
# The 7th grade halls keep these widths.
HALL_WIDTHS = {"7N": 20, "7E": 20, "7S": 16, "7W": 16}

WALL_HEIGHT = 14
TALL_HEIGHT = 30
TALL_WALLS = ("GymNorth", "GymSouth", "GymWest", "GymEast")

# The wall parts that can be run on, TEMPORARY spots, each with the way its run side faces along z.
# GymWest is left out on purpose: it runs above the stairs and the gallery.
WALL_RUNS = {
    "GymNorth_01": 1,
    "GymHallNorth_01": 1,
    "GymHallSouth_01": -1,
    "Link8WNorth_01": 1,
    "Link8WSouth_01": -1,
}
WALL_RUN_LEAST = 20  # studs long
WALL_RUN_CLEAR = 12  # studs of clear floor in front, so that the landing is seen

WALLS = {
    # 7th grade wing
    "OuterWest": (-70, -68, -50, 50),
    "NorthHallNorth": (-68, 30, -50, -48),
    "SouthHallSouth": (-68, 30, 48, 50),
    "EastHallEast": (28, 30, -48, 48),
    "RoomDWest": (-48, -46, -68, -50),
    "RoomDEast": (-6, -4, -68, -50),
    "RoomDNorth": (-46, -6, -68, -66),
    "RoomCWest": (-52, -50, 50, 66),
    "RoomCSouth": (-50, -12, 64, 66),
    "LockerAreaNorth": (30, 68, -22, -20),
    "LockerAreaSouth": (30, 68, 24, 26),
    "LockerAreaEast": (68, 70, -22, 26),
    "BlockNorth": (-52, 8, -28, -26),
    "BlockSouth": (-52, 8, 30, 32),
    "BlockWest": (-52, -50, -26, 30),
    "BlockEast": (6, 8, -26, 30),
    "DividerAB": (-23, -21, -26, 30),
    # Front of the school
    "FrontNorth": (70, 174, -18, -16),
    "FrontSouth": (70, 174, 24, 26),
    "LobbyEast": (110, 112, -16, 24),
    "OfficeDivider": (142, 144, -16, 24),
    "LinkNWest": (88, 90, 26, 54),
    "LinkNEast": (110, 112, 26, 54),
    # Main hall and library
    "MainNorth": (54, 154, 54, 56),
    "MainSouth": (54, 154, 152, 154),
    "MainWest": (54, 56, 56, 152),
    "MainEast": (152, 154, 56, 152),
    "LibraryNorth": (76, 132, 76, 78),
    "LibrarySouth": (76, 132, 130, 132),
    "LibraryWest": (76, 78, 78, 130),
    "LibraryEast": (130, 132, 78, 130),
    # West hall and gymnasium
    "WestHallWest": (-12, -10, 50, 68),
    "WestHallNorth": (0, 4, 50, 52),
    "WestHallEast": (10, 12, 52, 102),
    "WestHallCorner": (10, 54, 102, 104),
    "WestHallSouth": (-10, 54, 124, 126),
    "GymNorth": (-62, -14, 68, 70),
    "GymSouth": (-62, -10, 128, 132),
    "GymWest": (-62, -60, 70, 128),
    "GymEast": (-14, -10, 68, 128),
    # South hall
    "GymHallWest": (-42, -40, 132, 150),
    "GymHallNorth": (-10, 54, 130, 132),
    "GymHallEast": (52, 54, 132, 152),
    "GymHallSouth": (-40, 32, 148, 150),
    "SouthHallTop": (52, 54, 152, 154),
    "SouthHallWest": (30, 32, 150, 202),
    "SouthHallInner": (52, 54, 154, 180),
    "SouthHallNorth": (54, 102, 178, 180),
    "SouthHallLower": (32, 102, 200, 202),
    "SouthHallLegNorthWest": (100, 102, 154, 178),
    "SouthHallLegWest": (100, 102, 202, 222),
    "SouthHallLegEast": (122, 124, 154, 224),
    "SouthHallLegEnd": (100, 122, 222, 224),
    "Link8WNorth": (124, 174, 204, 206),
    "Link8WSouth": (124, 174, 220, 222),
    # East hall and cafeteria
    "EastHallWest": (154, 160, 54, 152),
    "EastHallNorth": (154, 246, 50, 54),
    "EastHallEnd": (244, 246, 54, 150),
    "EastHallBottom": (160, 248, 150, 152),
    "CafeteriaNorth": (176, 244, 74, 76),
    "CafeteriaSouth": (176, 244, 132, 134),
    "CafeteriaEast": (236, 238, 76, 132),
    "CafeteriaWest": (176, 178, 76, 132),
    "Link8NWest": (224, 226, 152, 170),
    "Link8NEast": (246, 248, 152, 170),
}
# The 6th and 8th grade wings are the same shape, 220 studs apart.
for _grade, _dz, (_left, _right) in (("Grade6", 0, "EF"), ("Grade8", 220, "GH")):
    WALLS.update(
        {
            _grade + "North": (174, 274, -50 + _dz, -48 + _dz),
            _grade + "South": (174, 274, 48 + _dz, 50 + _dz),
            _grade + "West": (174, 176, -48 + _dz, 48 + _dz),
            _grade + "East": (272, 274, -48 + _dz, 48 + _dz),
            _grade + "BlockNorth": (196, 252, -28 + _dz, -26 + _dz),
            _grade + "BlockSouth": (196, 252, 26 + _dz, 28 + _dz),
            _grade + "BlockWest": (196, 198, -26 + _dz, 26 + _dz),
            _grade + "BlockEast": (250, 252, -26 + _dz, 26 + _dz),
            "Divider" + _left + _right: (223, 225, -26 + _dz, 26 + _dz),
        }
    )

DOOR_WIDTH = 10
DOOR_HEIGHT = 10
# (wall, from, to) along the wall's long axis.
DOORS = [
    # 7th grade wing
    ("BlockWest", -11, -1),
    ("BlockWest", 8, 18),
    ("BlockEast", -23, -13),
    ("BlockEast", 4, 14),
    ("SouthHallSouth", -47, -37),
    ("SouthHallSouth", -26, -16),
    ("NorthHallNorth", -44, -34),
    ("NorthHallNorth", -19, -9),
    ("EastHallEast", -3, 7),
    ("EastHallEast", 10, 20),
    ("SouthHallSouth", -10, 0),
    ("LockerAreaEast", -14, -4),
    # Front and centre
    ("LobbyEast", 12, 22),
    ("OfficeDivider", -14, -4),
    ("Grade6West", -4, 6),
    ("FrontSouth", 95, 105),
    ("MainNorth", 93, 103),
    ("MainWest", 105, 115),
    ("MainSouth", 104, 114),
    ("MainEast", 97, 107),
    ("EastHallWest", 97, 107),
    ("LibraryNorth", 116, 126),
    ("LibrarySouth", 80, 90),
    ("LibraryWest", 80, 90),
    # Gymnasium, south and east
    ("GymEast", 78, 88),
    ("GymSouth", -26, -16),
    ("SouthHallLegEast", 210, 220),
    ("Grade8West", 210, 220),
    ("Grade6South", 221, 231),
    ("EastHallNorth", 221, 231),
    ("CafeteriaWest", 78, 88),
    ("CafeteriaSouth", 189, 199),
    ("EastHallBottom", 231, 241),
    ("Grade8North", 231, 241),
    # Classrooms E to H
    ("Grade6BlockWest", -22, -12),
    ("Grade6BlockWest", 12, 22),
    ("Grade6BlockEast", -10, 0),
    ("Grade6BlockEast", 12, 22),
    ("Grade8BlockWest", 195, 205),
    ("Grade8BlockWest", 235, 245),
    ("Grade8BlockEast", 198, 208),
    ("Grade8BlockEast", 220, 230),
]

WINDOW_WIDTH = 8
WINDOW_BOTTOM, WINDOW_TOP = 3.5, 7.5
WINDOWS = [
    ("BlockWest", -22, -14),
    ("BlockEast", -7, 1),
    ("SouthHallSouth", -36, -28),
    ("NorthHallNorth", -30, -22),
    ("Grade6BlockWest", 0, 8),
    ("Grade6BlockEast", 2, 10),
    ("Grade8BlockWest", 226, 234),
    ("Grade8BlockEast", 210, 218),
]

# (name, wall, from, to): holes at floor level, Slide.GapHeight high, to slide through. They are
# not ways out. "LockerDivider" is the block of lockers in the locker area.
GAPS = [
    ("G1", "DividerAB", 16, 22),
    ("G2", "BlockSouth", -40, -34),
    ("G3", "BlockNorth", -11, -5),
    ("G4", "LockerDivider", 8, 14),
    ("G5", "DividerEF", 16, 22),
    ("G6", "Grade6BlockNorth", 208, 214),
    ("G7", "DividerGH", 236, 242),
    ("G8", "Grade8BlockSouth", 228, 234),
    ("G9", "CafeteriaNorth", 222, 228),
]
GAP_COUNT = 9
GAP_WIDTHS = (5, 6)
GAP_RUN_UP = 8  # clear floor needed on each side of a low gap, to build up a slide
DIVIDER = (40, 44, -14, 18)  # lockers in the locker area, with wall above

BANK_LENGTH = 12
BANK_HEIGHT = 7
# Locker banks: (area, wall cut for the bank, from, to, backing wall behind it)
BANKS = [
    ("7N", "NorthHallNorth", -66, -54, (-66, -54, -52, -50)),
    ("7N", "NorthHallNorth", 4, 16, (4, 16, -52, -50)),
    ("7S", "SouthHallSouth", -66, -54, (-66, -54, 50, 52)),
    ("7S", "SouthHallSouth", 4, 16, (4, 16, 50, 52)),
    ("7E", "EastHallEast", -44, -32, (30, 32, -44, -32)),
    ("7E", "EastHallEast", 32, 44, (30, 32, 32, 44)),
    ("7W", "OuterWest", -30, -18, (-72, -70, -30, -18)),
    ("7W", "OuterWest", 18, 30, (-72, -70, 18, 30)),
]
# Two banks on each outer wall of the 6th grade (not its south wall) and 8th grade wings.
for _grade, _dz, _sides in (("6", 0, "NEW"), ("8", 220, "NESW")):
    for _side in _sides:
        for _low in (True, False):
            if _side in "NS":
                _a, _b = (180, 192) if _low else (256, 268)
                _z = (-52, -50) if _side == "N" else (50, 52)
                _wall = "Grade%s%s" % (_grade, "North" if _side == "N" else "South")
                BANKS.append((_grade, _wall, _a, _b, (_a, _b, _z[0] + _dz, _z[1] + _dz)))
            else:
                _a, _b = (-44 + _dz, -32 + _dz) if _low else (32 + _dz, 44 + _dz)
                _x = (172, 174) if _side == "W" else (274, 276)
                _wall = "Grade%s%s" % (_grade, "West" if _side == "W" else "East")
                BANKS.append((_grade, _wall, _a, _b, (_x[0], _x[1], _a, _b)))

# Furniture that is solid to the ceiling and blocks views.
FULL = {
    "TrophyCase": (88, 92, -4, 12),
    "LockerRow": (54, 58, -8, 8),
    "CafePillar_1": (180, 190, 104, 108),
    "CafePillar_2": (206, 210, 98, 114),
    "FilingWall": (156, 160, -10, 2),
    "Bookcase_1": (90, 94, 84, 124),
    "Bookcase_2": (114, 118, 84, 124),
}

TABLE_HEIGHT = 3
TABLES = {
    "A": [(x, x + 4, z, z + 8) for x in (-43, -33) for z in (-19, -4)],
    "B": [(x, x + 4, z, z + 8) for x in (-15, -5) for z in (-19, -4)],
    "C": [(-43, -35, 56, 59), (-27, -19, 56, 59)],
    "D": [(-39, -31, -60, -56), (-21, -13, -60, -56)],
    "E": [(x, x + 4, z, z + 8) for x in (204, 213) for z in (-18, -3)],
    "F": [(x, x + 4, z, z + 8) for x in (231, 240) for z in (-18, -3)],
    "G": [(x, x + 4, z, z + 8) for x in (204, 213) for z in (204, 219)],
    "H": [(231, 235, 204, 212), (240, 244, 204, 212), (231, 235, 218, 226), (240, 244, 218, 226)],
    "Cafeteria": [(190, 202, 92, 96)] + [(214, 226, z, z + 4) for z in (88, 101, 114)],
    "Library": [(100, 108, 96, 100), (100, 108, 108, 112)],
}

# name: (colour, name on the picture, where the picture writes it, box)
LANDMARKS = {
    "FrontOffice_Counter": ((150, 100, 60), "counter", (122, 11), (120, 124, 0, 4, -6, 8)),
    "Principal_Desk": ((110, 60, 40), "desk", (164, 19), (160, 168, 0, 3, 12, 16)),
    "Library_Globe": ((40, 130, 200), "globe", (116, 81), (100, 108, 0, 8, 84, 92)),
    "Cafeteria_ServingCounter": (
        (200, 120, 40),
        "serving counter",
        (196, 83),
        (200, 218, 0, 8, 76, 79),
    ),
}
# The landmarks a standing player can see over. Every other one must be taller than the eyes.
SEE_OVER = ("FrontOffice_Counter", "Principal_Desk")

# The gymnasium gallery, with a stair at each end rising south to meet it. The steps are only seen. What a
# body meets is an invisible slope along their front edges, and a level landing over the last step,
# because at a sprint every step brakes a runner.
GALLERY = (-60, -14, 15, 16, 118, 128)
STAIRS = {"West": (-60, -52), "East": (-22, -14)}  # name: (x0, x1)
STAIR_STEPS = 16
STAIR_RISE = 1
STAIR_DEPTH = 1.4
GALLERY_HEADROOM = 10  # least clear height under the gallery
SLOPE_LEAST_SPEED = 19  # studs/s over the ground that a sprinter keeps on the slope
SLOPE_RUN_UP = 6  # studs kept clear in front of the foot of a slope

# name: (axis the face runs along, plane, from, to, side it faces, text). "x" faces run east-west
# at z = plane; "z" faces run north-south at x = plane. The side is -1 (north/west) or 1.
MURALS = {
    "Mural_7": ("x", -28, -40, -26, -1, "7"),
    "Mural_6": ("x", -28, 230, 244, -1, "6"),
    "Mural_8": ("x", 192, 230, 244, -1, "8"),
    "Mural_Main": ("z", 132, 98, 112, 1, "MAIN HALL"),
    "Mural_South": ("z", 102, 205, 219, 1, "SOUTH HALL"),
    "Mural_East": ("z", 176, 98, 112, -1, "EAST HALL"),
    "Mural_West": ("z", -10, 100, 114, 1, "WEST HALL"),
    "Mural_Gym": ("z", -60, 78, 92, 1, "GYM"),
    "Mural_Entrance": ("x", -16, 95, 109, 1, "MAIN ENTRANCE"),
}
MURAL_BOTTOM, MURAL_TOP = 2, 9
# Restroom doors, which are flat closed panels: (axis, plane, from, to, side it faces)
RESTROOM_DOORS = [
    ("x", 148, -20, -16, -1),
    ("x", 148, -10, -6, -1),
    ("x", 28, 205, 209, 1),
    ("x", 28, 215, 219, 1),
    ("x", 192, 205, 209, -1),
    ("x", 192, 215, 219, -1),
]
RESTROOM_HEIGHT = 8
PANEL_PROUD = 0.1  # how far a mural, sign or panel stands out from its wall
SIGN_WIDTH = 9
SIGN_BOTTOM, SIGN_TOP = 10.8, 13.2

# The waiting room, where players spend the time between rounds: a closed greybox room away from the
# school, off the baseplate and out of sight and earshot. It is not the school's front "Lobby" above.
WAITING_ROOM = (82, 122, -315, -285)  # inside, under a ceiling at WALL_HEIGHT
WAITING_WALL = 2
# Its spawn pads (x, z), all facing north, towards the sign.
WAITING_SPAWNS = [(88, -297), (100, -297), (112, -297), (94, -289), (106, -289), (116, -289)]
WAITING_PADS = 6  # one for each player of a full server
WAITING_SIGN = (92, 112, 6, 12)  # (x0, x1, y0, y1) on the north wall. The client writes on it.

# (name, box)
ROOF = [
    ("Roof_North", (-72, 276, 14, 15, -68, 68)),
    ("Roof_West", (-72, -62, 14, 15, 68, 132)),
    ("Roof_East", (-10, 276, 14, 15, 68, 132)),
    ("Roof_South", (-72, 276, 14, 15, 132, 272)),
    ("Roof_Gym", (-62, -10, 30, 31, 68, 132)),
]

# The way a pad faces, as the marker's rotation: a turn about the vertical. North is -Z.
FACINGS = {
    "N": [1, 0, 0, 0, 1, 0, 0, 0, 1],
    "E": [0, 0, -1, 0, 1, 0, 1, 0, 0],
    "S": [-1, 0, 0, 0, 1, 0, 0, 0, -1],
    "W": [0, 0, 1, 0, 1, 0, -1, 0, 0],
}
FACING_CLEAR = 10  # least clear view ahead of a pad, in studs
FACING_SPREAD = 10  # degrees either side of straight ahead that must be as clear
# zone: the way each of its pads faces, in the order below
STUDENT_FACINGS = {1: "SSESW", 2: "EEEEE", 3: "NNNNN", 4: "WWWWW"}
CHASER_FACINGS = {1: "S", 2: "S"}

# zone: its spawn pads (x, z)
STUDENT_SPAWNS = {
    1: [(-43, -63), (-35, -63), (-26, -55), (-17, -63), (-9, -63)],  # Classroom D
    2: [(-54, 78), (-54, 86), (-46, 78), (-46, 86), (-38, 82)],  # Gymnasium
    3: [(238, 240), (246, 240), (246, 232), (238, 232), (230, 231)],  # Science lab
    4: [(232, 92), (232, 100), (232, 108), (232, 116), (232, 124)],  # Cafeteria
}
CHASER_SPAWNS = {1: (168, -10), 2: (104, 104)}  # Principal, Library
TASK_SPOTS = {
    "A": [(-41, 4, -15), (-31, 4, 0), (-30, 4, 27)],
    "B": [(-13, 4, -15), (-3, 4, 0), (-8, 4, 27)],
    "C": [(-39, 4, 57), (-23, 4, 57), (-31, 4, 63)],
    "D": [(-35, 4, -58), (-17, 4, -58), (-26, 4, -65)],
    "E": [(206, 4, -14), (215, 4, 1), (210, 4, 23)],
    "F": [(233, 4, -14), (242, 4, 1), (238, 4, 23)],
    "G": [(206, 4, 208), (215, 4, 223), (210, 4, 243)],
    "H": [(233, 4, 208), (242, 4, 222), (238, 4, 197)],
    "Cafeteria": [(196, 4, 94), (220, 4, 90), (220, 4, 103), (220, 4, 116)],
}
# Places a player can safely be put back to: name: (x, z)
SAFE_POINTS = {
    "7N": (-20, -38),
    "7E": (18, 0),
    "7S": (-48, 40),
    "7W": (-60, 2),
    "A": (-46, 5),
    "B": (2, -20),
    "C": (-31, 53),
    "D": (-9, -55),
    "L": (49, -10),
    "Lobby": (100, 4),
    "FrontOffice": (130, 12),
    "Principal": (150, -9),
    "LinkN": (100, 40),
    "MainN": (104, 66),
    "MainE": (142, 104),
    "MainS": (104, 142),
    "MainW": (66, 104),
    "Library": (104, 120),
    "6N": (224, -38),
    "6E": (262, 0),
    "6S": (224, 38),
    "6W": (186, -10),
    "E": (201, 8),
    "F": (247, -20),
    "8N": (224, 182),
    "8E": (262, 220),
    "8S": (224, 258),
    "8W": (186, 220),
    "G": (201, 219),
    "H": (228, 215),
    "WestHall": (0, 90),
    "WestCross": (32, 114),
    "Gym": (-36, 86),
    "GymHall": (0, 140),
    "SouthHall": (66, 190),
    "LinkS": (112, 190),
    "Link8W": (148, 213),
    "EastN": (202, 64),
    "EastW": (168, 110),
    "EastS": (212, 142),
    "Link8N": (236, 161),
    "Cafeteria": (200, 120),
}
# Where the locker's prompt is: in front of the middle of its number plate, so that someone who looks at
# the plate also looks at the prompt. The game draws the prompt's picture below the number.
LOCKER_MARKER_HEIGHT = 4.5
LOCKER_MARKER_OUT = 0.2  # studs in front of the bank's face

# One number plate on the middle of each bank, in the order of BANKS. The first digit is the grade.
# A symbol goes with each number, so that colour is never the only clue. The symbols are plain
# shapes that differ in outline.
LOCKER_NUMBERS = [701, 702, 703, 704, 705, 706, 707, 708]
LOCKER_NUMBERS += [601, 602, 603, 604, 605, 606]
LOCKER_NUMBERS += [801, 802, 803, 804, 805, 806, 807, 808]
LOCKER_SYMBOLS = "\u25b2\u25cf\u25a0\u2605\u25c6\u25bc"  # triangle, disc, square, star, diamond, triangle down
PLATE_WIDTH = 3
PLATE_BOTTOM, PLATE_TOP = 4, 5  # eye level
PLATE_PIXELS = 60  # per stud, as plates are read from closer than signs

TAG_COUNTS = {
    "StudentSpawn": 20,
    "ChaserSpawn": 2,
    "TaskSpot": 28,
    "Locker": 22,
    "LockerPlate": 22,
    "LastSafePoint": 42,
}

# The places a chased player can shake the chaser off. Each is checked and marked on the picture.
TABLE_LOOPS = [("Cafeteria", 2), ("A", 1), ("E", 2)]  # (room, table number)
HALL_LOOPS = [  # corners of a walk right round a block
    [(-60, -38), (18, -38), (18, 40), (-60, 40)],
    [(186, -38), (262, -38), (262, 38), (186, 38)],
    [(186, 182), (262, 182), (262, 258), (186, 258)],
    [(66, 66), (142, 66), (142, 142), (66, 142)],
]
TWO_DOOR_ROOMS = CLASSROOMS  # in one doorway and out the other

# The two ends of the school, for the end to end sprint: the outer corners of the north halls.
ENDS = ((-60, -38), (262, -38))
END_TO_END_SECONDS = (14, 18)  # flat out, at Student.SprintSpeed
ROOM_SEARCH_SECONDS = 40  # from any spawn to any named room, at Student.WalkSpeed
ZONE_SEPARATION = 100  # least distance between two student spawn zones

# Longest clear view, in studs. SIGHT_LIMIT holds with the low gaps closed. GAP_SIGHT_LIMIT was
# accepted for views that exist only because of the low gaps.
SIGHT_LIMIT = 100
GAP_SIGHT_LIMIT = 135
BODY_HEIGHT = 5
BODY_HALF_WIDTH = 2.5
# A runner who clips a flat door jamb stops dead. Beside each door the pier's collision is therefore
# cut back by JAMB_DEPTH at the jamb edge, sloping out to the wall face over JAMB_CHAMFER studs.
# A deeper cut lets the first-person camera closer to the wall. The round body that BodyService adds
# slides off a corner only while the middle of the body is clear of it, so it still needs the slope.
JAMB_CHAMFER = 2
JAMB_DEPTH = 0.6
GAP_EDGE = 0.25  # dark surround that sets a gap's yellow strip apart from the hall colour bands

BAND_BOTTOM, BAND_TOP = 3.5, 5.5
STRIP_TOP = 4
PROUD = 0.05  # how far a colour band shows past its wall
INSET = 0.01  # keeps a band or strip end off the edge of an opening, so faces never flicker

WALL_COLOUR = (180, 180, 175)
FURNITURE_COLOUR = (125, 120, 115)
TABLE_COLOUR = (120, 115, 110)
FLOOR_COLOUR = (99, 95, 98)  # the baseplate's
ROOF_COLOUR = (95, 95, 100)
PANE_COLOUR = (200, 215, 220)
PANE_TRANSPARENCY = 0.6
STRIP_COLOUR = (255, 221, 0)
GAP_EDGE_COLOUR = (25, 25, 25)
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
STAIR_COLOUR = (150, 150, 145)
GALLERY_COLOUR = (160, 130, 90)
EDGE_COLOUR = (255, 150, 0)
SIGN_COLOUR = (245, 245, 240)
TEXT_COLOUR = (20, 20, 20)
RESTROOM_COLOUR = (100, 70, 55)

FILES = ("Walls", "Collision", "Colours", "Lockers", "Tables", "Windows", "Landmarks", "Slopes", "Roof", "Markers")


def default_layout():
    """The layout as one dictionary, so that checks can be tried against a broken copy."""
    return {
        "walls": dict(WALLS),
        "wall_runs": dict(WALL_RUNS),
        "doors": list(DOORS),
        "windows": list(WINDOWS),
        "gaps": list(GAPS),
        "banks": list(BANKS),
        "full": dict(FULL),
        "tables": {room: list(rects) for room, rects in TABLES.items()},
        "landmarks": dict(LANDMARKS),
        "murals": dict(MURALS),
        "student_spawns": {zone: list(pads) for zone, pads in STUDENT_SPAWNS.items()},
        "chaser_spawns": dict(CHASER_SPAWNS),
        "student_facings": dict(STUDENT_FACINGS),
        "chaser_facings": dict(CHASER_FACINGS),
        "task_spots": {room: list(spots) for room, spots in TASK_SPOTS.items()},
        "safe_points": dict(SAFE_POINTS),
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
        "student_zones": value("Spawn", "StudentZones"),
        "walk_speed": value("Student", "WalkSpeed"),
        "sprint_speed": value("Student", "SprintSpeed"),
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


def footprint(box):
    return (box.low[0], box.high[0], box.low[2], box.high[2])


def touches(a, b, reach=0.5):
    """Whether rectangle a, grown by `reach` along one axis at a time, overlaps rectangle b."""

    def over(p, q):
        return min(p[1], q[1]) - max(p[0], q[0]) > 1e-6 and min(p[3], q[3]) - max(p[2], q[2]) > 1e-6

    return over((a[0] - reach, a[1] + reach, a[2], a[3]), b) or over(
        (a[0], a[1], a[2] - reach, a[3] + reach), b
    )


def in_rects(rects, x, z):
    return any(r[0] < x < r[1] and r[2] < z < r[3] for r in rects)


def area_rects():
    return [rect for area in AREAS.values() for rect in area[5]]


def named_rooms():
    return [name for name, area in AREAS.items() if area[1]]


def face_box(axis, plane, start, end, into, proud, y0, y1):
    """A thin box standing out from a wall face towards `into`."""
    low, high = sorted((plane, plane + into * proud))
    if axis == "x":
        return (start, end, y0, y1, low, high)
    return (low, high, y0, y1, start, end)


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


def door_openings(layout, wall):
    """The holes for a wall's doorways, as (from, to, y0, y1). Every doorway is cut from these."""
    return [(a, b, 0, DOOR_HEIGHT) for name, a, b in layout["doors"] if name == wall]


def wall_openings(layout, wall):
    """Everything cut out of a wall except low gaps, as (from, to, y0, y1)."""
    found = door_openings(layout, wall)
    found += [(a, b, WINDOW_BOTTOM, WINDOW_TOP) for name, a, b in layout["windows"] if name == wall]
    found += [(a, b, 0, BANK_HEIGHT) for _, name, a, b, _ in layout["banks"] if name == wall]
    return found


def gap_openings(layout, config, wall):
    return [(a, b, 0, config["gap_height"]) for _, name, a, b in layout["gaps"] if name == wall]


def open_length(layout, wall, edge, into, way, length):
    """How far from a doorway edge a wall's face is open to clip, at most `length`.

    way is -1 for the face on the low side and 1 for the high side. Another wall may stand against
    the face, back to back or end on. The doorway's side then carries straight on into it, and
    cutting back there would leave a notch to catch in.
    """
    rect = layout["walls"][wall]
    along, across = ((0, 1), (2, 3)) if runs_along(rect) == "x" else ((2, 3), (0, 1))
    face = rect[across[way > 0]]
    for other, rect_ in layout["walls"].items():
        low, high = rect_[along[0]], rect_[along[1]]
        if other != wall and abs(rect_[across[way < 0]] - face) < 1e-6:
            near, far = sorted(((low - edge) * into, (high - edge) * into))
            if far > 0:
                length = min(length, max(0, near))
    return length


def door_jambs(layout, wall, start, end):
    """How the wall piece from start to end splits, if a doorway borders it, else None.

    Returns (from, to, depth, edge, into) stretches, in order along the wall. Where depth is zero
    the stretch is a plain wall. Where it is not, it is a jamb, at most JAMB_CHAMFER long, whose
    faces are cut back by that depth at the doorway edge. into points from the edge into the pier.
    """
    doors = door_openings(layout, wall)
    low = any(b == start for _, b, _, _ in doors)
    high = any(a == end for a, _, _, _ in doors)
    if not (low or high):
        return None
    # Two doors on a narrow pier share it, and a short pier gets a shorter jamb, at the same slope.
    length = min(JAMB_CHAMFER, (end - start) / (low + high))
    depth = JAMB_DEPTH * length / JAMB_CHAMFER
    stretches = []
    if low:
        stretches.append((start, start + length, depth, start, 1))
    if high:
        stretches.append((end - length, end, depth, end, -1))
    first, last = start + length * low, end - length * high
    if last > first:
        stretches.append((first, last, 0, None, 0))
    return sorted(stretches, key=lambda stretch: stretch[0])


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


def wall_pieces(layout, config, name):
    """The boxes a wall is cut into: (from, to, y0, y1)."""
    openings = wall_openings(layout, name) + gap_openings(layout, config, name)
    top = TALL_HEIGHT if name in TALL_WALLS else WALL_HEIGHT
    return split_wall(layout["walls"][name], openings, top)


def build_collision(layout, config):
    """Invisible collision for the piers beside doors."""
    parts = []
    for name, rect in layout["walls"].items():
        along_x = runs_along(rect) == "x"
        faces = (rect[2], rect[3]) if along_x else (rect[0], rect[1])

        def area(start, end, y0, y1, near, far):
            near, far = sorted((near, far))
            if along_x:
                return (start, end, y0, y1, near, far)
            return (near, far, y0, y1, start, end)

        for index, (a, b, y0, y1) in enumerate(wall_pieces(layout, config, name), 1):
            stretches = door_jambs(layout, name, a, b) if y0 == 0 else None
            jambs = [stretch for stretch in stretches or [] if stretch[2]]
            for order, (start, end, depth, edge, into) in enumerate(jambs, 1):
                label = "Jamb_%s_%02d_%d" % (name, index, order)
                core, wedges, fillers = [faces[0], faces[1]], [], []
                for side, way in (("a", -1), ("b", 1)):
                    length = open_length(layout, name, edge, into, way, end - start)
                    if not length:
                        continue
                    # A face open for less than the jamb gets a shorter cut, at the same slope.
                    cut = depth * length / (end - start)
                    core[way > 0] -= way * cut
                    face = faces[way > 0] - way * cut
                    reach = sorted((edge, edge + into * length))
                    wedges.append((side, way, reach, face, cut))
                    if length < end - start:
                        rest = sorted((edge + into * length, edge + into * (end - start)))
                        fillers.append((side, rest, face, faces[way > 0]))
                parts.append(collision_part(label, area(start, end, y0, y1, *core)))
                for side, rest, near, far in fillers:
                    box = area(rest[0], rest[1], y0, y1, near, far)
                    parts.append(collision_part(label + side + "_rest", box))
                for side, way, reach, face, cut in wedges:
                    box = area(reach[0], reach[1], y0, y1, face, face + way * cut)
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
        for index, (a, b, y0, y1) in enumerate(wall_pieces(layout, config, name), 1):
            label = "%s_%02d" % (name, index)
            stretches = door_jambs(layout, name, a, b) if y0 == 0 else None
            stretches = stretches or [(a, b, 0, None, 0)]
            for order, (start, end, depth, _, _) in enumerate(stretches):
                suffix = "abc"[order] if len(stretches) > 1 else ""
                box = column(span(rect, start, end), y0, y1)
                entry = part(label + suffix, box, WALL_COLOUR)
                if depth:
                    # Still seen and hit by rays, but its collision parts are what a body meets.
                    entry["properties"]["CanCollide"] = False
                if entry["name"] in layout["wall_runs"]:
                    entry["properties"]["Tags"] = ["WallRunnable"]
                parts.append(entry)
    for index, (area, _, _, _, backing) in enumerate(layout["banks"], 1):
        parts.append(part("Backing_%s_%d" % (area, index), column(backing), WALL_COLOUR))
    parts.append(part("LockerDividerTop", column(DIVIDER, BANK_HEIGHT), WALL_COLOUR))
    for name, rect in layout["full"].items():
        parts.append(part(name, column(rect), FURNITURE_COLOUR))
    return parts


def area_faces(layout, name):
    """The wall faces around one coloured area.

    Returns {(axis, plane, into): [(from, to, wall)]}, one entry for each wall that shows there.
    """
    faces = {}
    for x0, x1, z0, z1 in AREAS[name][5]:
        sides = (("x", z0, 1, x0, x1), ("x", z1, -1, x0, x1))
        sides += (("z", x0, 1, z0, z1), ("z", x1, -1, z0, z1))
        for axis, plane, into, start, end in sides:
            for wall, rect in layout["walls"].items():
                along, across = (rect[:2], rect[2:]) if axis == "x" else (rect[2:], rect[:2])
                if across[1 if into > 0 else 0] != plane:
                    continue
                a, b = max(start, along[0]), min(end, along[1])
                if b > a:
                    faces.setdefault((axis, plane, into), []).append((a, b, wall))
    return faces


def merge(intervals):
    out = []
    for a, b in sorted(intervals):
        if out and a <= out[-1][1] + 1e-9:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def subtract(intervals, holes, margin):
    for low, high in holes:
        low, high = low - margin, high + margin
        intervals = [
            piece
            for a, b in intervals
            for piece in ((a, min(b, low)), (max(a, high), b))
            if piece[1] - piece[0] > margin
        ]
    return intervals


def build_colours(layout, config, flush):
    """Colour bands and gap strips. `flush` is every box that stands against a wall face."""
    parts, counts = [], {}
    solid = list(layout["walls"].values()) + [bank[4] for bank in layout["banks"]]

    def is_wall(axis, along, across):
        x, z = (along, across) if axis == "x" else (across, along)
        return in_rects(solid, x, z)

    for name, area in AREAS.items():
        if not area[3]:
            continue
        for (axis, plane, into), found in area_faces(layout, name).items():
            pieces = []
            for start, end in merge([(a, b) for a, b, _ in found]):
                ends = []
                for value, way in ((start, -1), (end, 1)):
                    beyond = value + way * 0.02
                    inner = is_wall(axis, beyond, plane + into * 0.02)
                    corner = not inner and not is_wall(axis, beyond, plane - into * 0.02)
                    # Bands along X take each corner and bands along Z stop against them.
                    if axis == "z":
                        ends.append(value - way * PROUD)
                    elif corner:
                        ends.append(value + way * PROUD)
                    else:
                        ends.append(value - way * INSET)
                pieces.append(tuple(ends))
            holes = [
                (a, b)
                for _, _, wall in found
                if runs_along(layout["walls"][wall]) == axis
                for a, b, _, _ in wall_openings(layout, wall)
            ]
            for x0, x1, y0, y1, z0, z1 in flush:
                box = (x0, x1, y0, y1, z0, z1)
                if y0 >= BAND_TOP or y1 <= BAND_BOTTOM:
                    continue
                # The side of the box against the wall is its low side if the area is beyond it.
                if abs(box[(0 if axis == "z" else 4) + (0 if into > 0 else 1)] - plane) > 1e-6:
                    continue
                holes.append((x0, x1) if axis == "x" else (z0, z1))
            pieces = [(a, b, BAND_BOTTOM) for a, b in subtract(pieces, holes, INSET)]
            for _, wall, low, high in layout["gaps"]:
                if not any(wall == w for _, _, w in found):
                    continue
                if runs_along(layout["walls"][wall]) != axis:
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
            for a, b, bottom in pieces:
                middle = (a + b) / 2
                wall = next((w for c, d, w in found if c <= middle <= d), found[0][2])
                counts[(name, wall)] = counts.get((name, wall), 0) + 1
                label = "Band_%s_%s_%02d" % (name, wall, counts[(name, wall)])
                low, high = plane - PROUD, plane + PROUD
                box = (
                    (a, b, bottom, BAND_TOP, low, high)
                    if axis == "x"
                    else (low, high, bottom, BAND_TOP, a, b)
                )
                colour = COLOURS[area[3]]
                parts.append(part(label, box, colour, solid=False, CastShadow=False))

    bottom = config["gap_height"] + INSET
    for name, wall, a, b in layout["gaps"]:
        rect = wall_rect(layout, wall)
        if runs_along(rect) == "x":
            axis, faces = "x", (("North", rect[2]), ("South", rect[3]))
        else:
            axis, faces = "z", (("West", rect[0]), ("East", rect[1]))
        for side, plane in faces:
            low, high = plane - PROUD, plane + PROUD
            start, end = a + INSET, b - INSET
            box = (
                (start, end, bottom, STRIP_TOP, low, high)
                if axis == "x"
                else (low, high, bottom, STRIP_TOP, start, end)
            )
            label = "GapStrip_%s_%s" % (name, side)
            parts.append(part(label, box, STRIP_COLOUR, solid=False, CastShadow=False))
            for piece, start, end, y0, y1 in (
                ("Low", a - GAP_EDGE, a + INSET, bottom, STRIP_TOP),
                ("High", b - INSET, b + GAP_EDGE, bottom, STRIP_TOP),
                ("Top", a - GAP_EDGE, b + GAP_EDGE, STRIP_TOP, STRIP_TOP + GAP_EDGE),
            ):
                box = (
                    (start, end, y0, y1, low, high)
                    if axis == "x"
                    else (low, high, y0, y1, start, end)
                )
                label = "GapEdge_%s_%s_%s" % (name, side, piece)
                parts.append(part(label, box, GAP_EDGE_COLOUR, solid=False, CastShadow=False))
    return parts


def build_lockers(layout, config):
    parts = []
    for index, (area, wall, a, b, _) in enumerate(layout["banks"], 1):
        rect = span(layout["walls"][wall], a, b)
        label = "Lockers_%s_%d" % (area, index)
        parts.append(part(label, column(rect, 0, BANK_HEIGHT), COLOURS[AREAS[area][3]]))
    openings = gap_openings(layout, config, "LockerDivider")
    pieces = split_wall(DIVIDER, openings, BANK_HEIGHT)
    for index, (a, b, y0, y1) in enumerate(pieces, 1):
        label = "Lockers_Divider" + ("_%02d" % index if len(pieces) > 1 else "")
        parts.append(part(label, column(span(DIVIDER, a, b), y0, y1), (135, 140, 145)))
    return parts


def build_tables(layout):
    return [
        part("Table_%s%d" % (room, index), column(rect, 0, TABLE_HEIGHT), TABLE_COLOUR)
        for room, rects in layout["tables"].items()
        for index, rect in enumerate(rects, 1)
    ]


def build_windows(layout):
    parts = []
    for index, (wall, a, b) in enumerate(layout["windows"], 1):
        box = column(span(layout["walls"][wall], a, b), WINDOW_BOTTOM, WINDOW_TOP)
        label = "Window_%s_%d" % (wall, index)
        parts.append(part(label, box, PANE_COLOUR, Transparency=PANE_TRANSPARENCY))
    return parts


def panel(name, axis, plane, start, end, into, y0, y1, colour, text=None, pixels=30):
    """A flat, non-colliding panel on a wall face, with its text if it has any."""
    box = face_box(axis, plane, start, end, into, PANEL_PROUD, y0, y1)
    entry = part(name, box, colour, solid=False, CastShadow=False)
    if text:
        # A part's Front face points north (-Z).
        side = {("x", -1): "Front", ("x", 1): "Back", ("z", -1): "Left", ("z", 1): "Right"}
        label = {
            "Size": {"UDim2": [[1, 0], [1, 0]]},
            "BackgroundTransparency": 1,
            "Text": text,
            "TextColor3": [round(c / 255, 6) for c in TEXT_COLOUR],
            "TextScaled": True,
        }
        entry["children"] = [
            {
                "name": "Face",
                "className": "SurfaceGui",
                "properties": {
                    "Face": side[(axis, into)],
                    "SizingMode": "PixelsPerStud",
                    "PixelsPerStud": pixels,
                },
                "children": [{"name": "Label", "className": "TextLabel", "properties": label}],
            }
        ]
    return entry


def doorway_sides(layout, wall, a, b):
    """The named rooms on a doorway, as (room, axis, outer face of the wall, direction out)."""
    rect = span(layout["walls"][wall], a, b)
    axis = runs_along(layout["walls"][wall])
    found = []
    for room in named_rooms():
        for inside in AREAS[room][5]:
            if not touches(rect, inside):
                continue
            low, high = (rect[2], rect[3]) if axis == "x" else (rect[0], rect[1])
            middle = sum(inside[2:] if axis == "x" else inside[:2]) / 2
            plane, out = (high, 1) if middle < low else (low, -1)
            found.append((room, axis, plane, out))
    return found


def locker_label(index):
    """The number and the symbol of a bank, counted from 0."""
    return LOCKER_NUMBERS[index], LOCKER_SYMBOLS[index % len(LOCKER_SYMBOLS)]


def bank_front(layout, bank):
    """(axis, plane, middle, into) of the face of a locker bank that its area sees."""
    _, wall, a, b, _ = bank
    rect = span(layout["walls"][wall], a, b)
    axis = runs_along(rect)
    middle = (a + b) / 2
    low, high = (rect[2], rect[3]) if axis == "x" else (rect[0], rect[1])
    x, z = (middle, high + 0.5) if axis == "x" else (high + 0.5, middle)
    if in_rects(area_rects(), x, z):
        return axis, high, middle, 1
    return axis, low, middle, -1


def build_plates(layout):
    parts = []
    for index, bank in enumerate(layout["banks"]):
        axis, plane, middle, into = bank_front(layout, bank)
        start, end = middle - PLATE_WIDTH / 2, middle + PLATE_WIDTH / 2
        name = "LockerPlate_%s_%d" % (bank[0], index + 1)
        text = "%d %s" % locker_label(index)
        y = (PLATE_BOTTOM, PLATE_TOP)
        plate = panel(name, axis, plane, start, end, into, *y, SIGN_COLOUR, text, PLATE_PIXELS)
        plate["properties"]["Tags"] = ["LockerPlate"]
        parts.append(plate)
    return parts


def build_landmarks(layout):
    parts = build_plates(layout)
    for name, (colour, _, _, box) in layout["landmarks"].items():
        parts.append(part(name, box, colour))
    for side, (x0, x1) in STAIRS.items():
        start = GALLERY[4] - STAIR_STEPS * STAIR_DEPTH
        for n in range(1, STAIR_STEPS + 1):
            z0, z1 = start + STAIR_DEPTH * (n - 1), start + STAIR_DEPTH * n
            box = (x0, x1, 0, STAIR_RISE * n, z0, z1)
            # Rays still stop at them, as at everything that is seen.
            step = part("Stair_%s_%02d" % (side, n), box, STAIR_COLOUR)
            step["properties"].update(CanCollide=False, CanTouch=False)
            parts.append(step)
    parts.append(part("Gallery", GALLERY, GALLERY_COLOUR))
    # A bright edge along the open side of the gallery, between the stairs.
    left, right = STAIRS["West"][1], STAIRS["East"][0]
    y0, y1, z = GALLERY[2], GALLERY[3], GALLERY[4]
    for name, box in (
        ("Gallery_EdgeTop", (left, right, y1, y1 + PROUD, z, z + 1)),
        ("Gallery_EdgeFront", (left, right, y0, y1, z - PROUD, z)),
    ):
        parts.append(part(name, box, EDGE_COLOUR, solid=False, CastShadow=False))
    for name, (axis, plane, start, end, into, text) in layout["murals"].items():
        y = (MURAL_BOTTOM, MURAL_TOP)
        parts.append(panel(name, axis, plane, start, end, into, *y, SIGN_COLOUR, text))
    for index, (axis, plane, start, end, into) in enumerate(RESTROOM_DOORS, 1):
        name = "Restroom_%d" % index
        parts.append(
            panel(name, axis, plane, start, end, into, 0, RESTROOM_HEIGHT, RESTROOM_COLOUR)
        )
    signs = {}
    for wall, a, b in layout["doors"]:
        for room, axis, plane, out in doorway_sides(layout, wall, a, b):
            start = (a + b) / 2 - SIGN_WIDTH / 2
            signs[room] = signs.get(room, 0) + 1
            name = "Sign_%s_%d" % (room, signs[room])
            y = (SIGN_BOTTOM, SIGN_TOP)
            end = start + SIGN_WIDTH
            parts.append(
                panel(name, axis, plane, start, end, out, *y, SIGN_COLOUR, AREAS[room][1])
            )
    return parts


def build_slopes():
    """What a body walks on over the steps. In a folder of its own, so that it can be left out by name."""
    parts = []
    top = STAIR_STEPS * STAIR_RISE
    foot = GALLERY[4] - (STAIR_STEPS + 1) * STAIR_DEPTH
    edge = GALLERY[4] - STAIR_DEPTH  # the front of the last step
    hidden = {"Transparency": 1, "CastShadow": False}
    for side, (x0, x1) in STAIRS.items():
        # A wedge is high at its own +Z, which is south here. It is solid down to the floor.
        parts.append(
            part("Slope_%s" % side, (x0, x1, 0, top, foot, edge), class_name="WedgePart", **hidden)
        )
        parts.append(part("Landing_%s" % side, (x0, x1, 0, top, edge, GALLERY[4]), **hidden))
    return parts


def marker(name, tag, position, size, class_name="Part", zone=None, **properties):
    x, y, z = position
    half = [s / 2 for s in size]
    box = (x - half[0], x + half[0], y - half[1], y + half[1], z - half[2], z + half[2])
    entry = part(
        name,
        box,
        class_name=class_name,
        solid=False,
        Transparency=1,
        CastShadow=False,
        Tags=[tag],
        **properties,
    )
    if zone is not None:
        entry["attributes"] = {"Zone": zone}
    return entry


def face(entry, way):
    entry["properties"]["CFrame"][3:] = FACINGS[way]
    return entry


def build_markers(layout):
    parts = []
    for zone, pads in layout["student_spawns"].items():
        for index, (x, z) in enumerate(pads, 1):
            entry = marker(
                "StudentSpawn_%d_%d" % (zone, index),
                "StudentSpawn",
                (x, 0.5, z),
                (4, 1, 4),
                class_name="SpawnLocation",
                zone=zone,
                Neutral=True,
                Duration=0,
            )
            parts.append(face(entry, layout["student_facings"][zone][index - 1]))
    for zone, (x, z) in layout["chaser_spawns"].items():
        entry = marker(
            "ChaserSpawn_%d" % zone,
            "ChaserSpawn",
            (x, 0.5, z),
            (4, 1, 4),
            class_name="SpawnLocation",
            zone=zone,
            Neutral=True,
            Duration=0,
        )
        parts.append(face(entry, layout["chaser_facings"][zone]))
    for room, spots in layout["task_spots"].items():
        for index, position in enumerate(spots, 1):
            parts.append(marker("TaskSpot_%s%d" % (room, index), "TaskSpot", position, (1, 1, 1)))
    for index, bank in enumerate(layout["banks"]):
        axis, plane, middle, into = bank_front(layout, bank)
        # On the side its area is.
        out = plane + into * LOCKER_MARKER_OUT
        x, z = (middle, out) if axis == "x" else (out, middle)
        position = (x, LOCKER_MARKER_HEIGHT, z)
        entry = marker("Locker_%s_%d" % (bank[0], index + 1), "Locker", position, (1, 1, 1))
        number, symbol = locker_label(index)
        entry["attributes"] = {"Number": number, "Symbol": symbol}
        parts.append(entry)
    for name, (x, z) in layout["safe_points"].items():
        label = "LastSafePoint_%s" % name
        parts.append(marker(label, "LastSafePoint", (x, 0.5, z), (1, 1, 1)))
    return parts


def build_lobby():
    """The waiting room's parts."""
    x0, x1, z0, z1 = WAITING_ROOM
    left, right, north, south = x0 - WAITING_WALL, x1 + WAITING_WALL, z0 - WAITING_WALL, z1 + WAITING_WALL
    parts = [
        part("Lobby_Floor", (left, right, -1, 0, north, south), FLOOR_COLOUR),
        part("Lobby_WallNorth", (left, right, 0, WALL_HEIGHT, north, z0), WALL_COLOUR),
        part("Lobby_WallSouth", (left, right, 0, WALL_HEIGHT, z1, south), WALL_COLOUR),
        part("Lobby_WallWest", (left, x0, 0, WALL_HEIGHT, z0, z1), WALL_COLOUR),
        part("Lobby_WallEast", (x1, right, 0, WALL_HEIGHT, z0, z1), WALL_COLOUR),
        part(
            "Lobby_Roof",
            (left, right, WALL_HEIGHT, WALL_HEIGHT + 1, north, south),
            ROOF_COLOUR,
            CastShadow=False,
        ),
    ]
    for index, (x, z) in enumerate(WAITING_SPAWNS, 1):
        entry = marker(
            "LobbySpawn_%d" % index,
            "LobbySpawn",
            (x, 0.5, z),
            (4, 1, 4),
            class_name="SpawnLocation",
            Neutral=True,
            Duration=0,
        )
        parts.append(face(entry, "N"))
    start, end, y0, y1 = WAITING_SIGN
    sign = panel("Lobby_Sign", "x", z0, start, end, 1, y0, y1, SIGN_COLOUR, "LOBBY")
    sign["properties"]["Tags"] = ["LobbySign"]
    parts.append(sign)
    return parts


def part_box(entry):
    centre, size = entry["properties"]["CFrame"][:3], entry["properties"]["Size"]
    return tuple(c + way * s / 2 for c, s in zip(centre, size) for way in (-1, 1))


def build_models(layout, config):
    """File name to the text of its .model.json, one part per line."""
    landmarks = build_landmarks(layout)
    # Bands stop where something else stands against the wall.
    flush = [part_box(p) for p in landmarks if not p["name"].startswith(("Sign_", "LockerPlate_"))]
    groups = {
        "Walls": build_walls(layout, config),
        "Collision": build_collision(layout, config),
        "Colours": build_colours(layout, config, flush),
        "Lockers": build_lockers(layout, config),
        "Tables": build_tables(layout),
        "Windows": build_windows(layout),
        "Landmarks": landmarks,
        "Slopes": build_slopes(),
        "Roof": [part(name, box, ROOF_COLOUR, CastShadow=False) for name, box in ROOF],
        "Markers": build_markers(layout),
    }
    return {name: model_text(groups[name]) for name in FILES}


def model_text(parts):
    lines = ",\n".join("    " + json.dumps(entry) for entry in parts)
    return '{\n  "className": "Folder",\n  "children": [\n%s\n  ]\n}\n' % lines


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
        self.attributes = entry.get("attributes", {})
        self.zone = self.attributes.get("Zone")
        self.children = entry.get("children", [])

    def contains(self, x, y, z):
        if not all(low < v < high for v, low, high in zip((x, y, z), self.low, self.high)):
            return False
        if self.class_name != "WedgePart":
            return True
        offset = [v - c for v, c in zip((x, y, z), self.centre)]
        local = [sum(self.rotation[n][k] * offset[n] for n in range(3)) for k in range(3)]
        # A wedge fills what is under the slope from its front bottom edge to its back top edge.
        return local[1] / self.local_size[1] < local[2] / self.local_size[2]


    def text(self):
        for gui in self.children:
            for label in gui.get("children", []):
                return label["properties"].get("Text"), gui["properties"].get("Face")
        return None, None


def parse_models(models):
    return [Box(name, entry) for name in FILES for entry in json.loads(models[name])["children"]]


def overlap(a, b, axis):
    return min(a.high[axis], b.high[axis]) - max(a.low[axis], b.low[axis])


def frange(start, end, step):
    """Sample points at the middle of each step, so they never sit on a part's face."""
    return [start + step * (i + 0.5) for i in range(int(round((end - start) / step)))]


class Grid:
    """Boxes bucketed by plan position, to look up what is at a point."""

    CELL = 16

    def __init__(self, boxes):
        self.cells = {}
        for box in boxes:
            for i in range(int(box.low[0] // self.CELL), int(box.high[0] // self.CELL) + 1):
                for k in range(int(box.low[2] // self.CELL), int(box.high[2] // self.CELL) + 1):
                    self.cells.setdefault((i, k), []).append(box)

    def hit(self, x, y, z):
        near = self.cells.get((int(x // self.CELL), int(z // self.CELL)), ())
        return any(box.contains(x, y, z) for box in near)


def reaches_into(box, area):
    """Whether a part and (x0, x1, y0, y1, z0, z1) share any space."""
    return all(
        min(box.high[n], area[2 * n + 1]) - max(box.low[n], area[2 * n]) > EPS for n in range(3)
    )


def through_runs(solid, rect, y0, y1):
    """Stretches along a wall where nothing collides between y0 and y1, right through it."""
    axis = runs_along(rect)
    first = 0 if axis == "x" else 2
    start, end = (rect[0], rect[1]) if axis == "x" else (rect[2], rect[3])
    area = column(rect, y0, y1)
    blocked = merge(
        [
            (box.low[first], box.high[first])
            for box in solid
            if reaches_into(box, area)
        ]
    )
    runs, at = [], start
    for a, b in blocked + [(end, end)]:
        if a - at > EPS:
            runs.append((number(at), number(min(a, end))))
        at = max(at, b)
    return runs


def find_doorways(colliding, layout):
    """Every hole as tall as a doorway in a wall, from the parts: (wall, from, to)."""
    found = []
    for wall, rect in layout["walls"].items():
        found += [(wall, a, b) for a, b in through_runs(colliding, rect, 0, DOOR_HEIGHT)]
    return found


def passages(layout, doorways):
    """Ways through. Where two walls stand back to back, their two openings are one way through.

    Each is (rectangle, axis of its walls, [doorway, ...]).
    """
    found = []
    for wall, a, b in doorways:
        axis = runs_along(layout["walls"][wall])
        rect, holes = span(layout["walls"][wall], a, b), [(wall, a, b)]
        for other in [p for p in found if p[1] == axis and p[2][0][1:] == (a, b)]:
            if touches(rect, other[0], 0.1):
                found.remove(other)
                rect = tuple(f(u, v) for f, u, v in zip((min, max, min, max), rect, other[0]))
                holes += other[2]
        found.append((rect, axis, holes))
    return found


def rect_areas(rect):
    return [name for name, area in AREAS.items() if any(touches(rect, r) for r in area[5])]


def cut_off(ways):
    """Areas that cannot be walked to from the first one through these passages."""
    nodes = [(name, rect) for name, area in AREAS.items() for rect in area[5]]
    spots = [rect for _, rect in nodes] + [way[0] for way in ways]
    seen, queue = {0}, [0]
    while queue:
        i = queue.pop()
        for j in range(len(spots)):
            if j not in seen and touches(spots[i], spots[j], 0.1):
                seen.add(j)
                queue.append(j)
    return sorted({name for i, (name, _) in enumerate(nodes) if i not in seen})


def check_doorways(colliding, layout, fail):
    """Returns the doorways found in the parts."""
    found = find_doorways(colliding, layout)
    wanted = set(layout["doors"])
    for wall, a, b in sorted(wanted - set(found)):
        fail("the doorway %g to %g in %s is not open at exactly that width" % (a, b, wall))
    for wall, a, b in sorted(set(found) - wanted):
        fail("there is an opening %g to %g in %s that is not a listed doorway" % (a, b, wall))
    for wall, a, b in found:
        if abs(b - a - DOOR_WIDTH) > EPS:
            fail("the doorway %g to %g in %s is not %g wide" % (a, b, wall, DOOR_WIDTH))

    ways = passages(layout, found)
    for rect, axis, holes in ways:
        wall, a, b = holes[0]
        if len(rect_areas(rect)) != 2:
            fail("the doorway %g to %g in %s does not join two areas" % (a, b, wall))
        # Nothing may stand in the way just in front of or behind it.
        x0, x1, z0, z1 = rect
        if axis == "x":
            z0, z1 = z0 - 3, z1 + 3
        else:
            x0, x1 = x0 - 3, x1 + 3
        for box in colliding:
            if volume_inside(box, (x0, x1, 0, DOOR_HEIGHT, z0, z1)) > EPS:
                fail("%s blocks the doorway %g to %g in %s" % (box.name, a, b, wall))

    for name in AREAS:
        count = sum(name in rect_areas(way[0]) for way in ways)
        if count < 2:
            fail("%s has %d ways out, under 2" % (name, count))
        if name in CLASSROOMS and count != 2:
            fail("classroom %s has %d doorways, not 2" % (name, count))
    lost = cut_off(ways)
    if lost:
        fail("cannot walk to %s" % ", ".join(lost))
    for i, (_, _, holes) in enumerate(ways):
        lost = cut_off(ways[:i] + ways[i + 1 :])
        if lost:
            wall, a, b = holes[0]
            fail("closing the doorway %g to %g in %s cuts off %s" % (a, b, wall, ", ".join(lost)))
    return found


# Views. A view is a level line. What blocks it is taken from the walls, furniture and lockers at
# the standing eye height; panes can be seen through. Tables, landmarks and stairs are left out, so
# a view is never kept short by something that may be moved.


def view_blockers(boxes, config, through_gaps):
    def at(height):
        return [
            footprint(b)
            for b in boxes
            if b.group in ("Walls", "Lockers", "Windows")
            and b.transparency == 0
            and b.low[1] < height < b.high[1]
        ]

    standing = at(config["eye_height"])
    if not through_gaps:
        return standing
    # Through the low gaps, only what is solid at both eye heights blocks.
    sliding = at(config["slide_eye_height"])
    both = set()
    for a in standing:
        for b in sliding:
            x0, x1 = max(a[0], b[0]), min(a[1], b[1])
            z0, z1 = max(a[2], b[2]), min(a[3], b[3])
            if x1 - x0 > EPS and z1 - z0 > EPS:
                both.add((x0, x1, z0, z1))
    return sorted(both)


RAY_CELL = 16


def ray_index(rects):
    grid = {}
    for r in rects:
        for i in range(int(r[0] // RAY_CELL), int(r[1] // RAY_CELL) + 1):
            for k in range(int(r[2] // RAY_CELL), int(r[3] // RAY_CELL) + 1):
                grid.setdefault((i, k), []).append(r)
    return grid


def cast(grid, x, z, dx, dz, limit=400):
    """How far a ray travels before it is inside one of the indexed rectangles."""
    i, k = int(x // RAY_CELL), int(z // RAY_CELL)
    step_i, step_k = 1 if dx > 0 else -1, 1 if dz > 0 else -1
    flat_x, flat_z = abs(dx) < 1e-12, abs(dz) < 1e-12
    next_x = 1e9 if flat_x else ((i + (dx > 0)) * RAY_CELL - x) / dx
    next_z = 1e9 if flat_z else ((k + (dz > 0)) * RAY_CELL - z) / dz
    per_x = 1e9 if flat_x else RAY_CELL / abs(dx)
    per_z = 1e9 if flat_z else RAY_CELL / abs(dz)
    best, reached = 1e9, 0
    while reached < limit:
        for r in grid.get((i, k), ()):
            enter, leave = 0, 1e9
            if flat_x:
                if not r[0] < x < r[1]:
                    continue
            else:
                a, b = (r[0] - x) / dx, (r[1] - x) / dx
                if a > b:
                    a, b = b, a
                if a > enter:
                    enter = a
                if b < leave:
                    leave = b
            if flat_z:
                if not r[2] < z < r[3]:
                    continue
            else:
                a, b = (r[2] - z) / dz, (r[3] - z) / dz
                if a > b:
                    a, b = b, a
                if a > enter:
                    enter = a
                if b < leave:
                    leave = b
            if leave - enter > 1e-9 and enter < best:
                best = enter
        reached = min(next_x, next_z)
        if best <= reached:
            return best
        if next_x < next_z:
            i += step_i
            next_x += per_x
        else:
            k += step_k
            next_z += per_z
    return min(best, limit)


SIDES = ((1, 1), (-1, 1), (-1, -1), (1, -1))


def corners(rects):
    """The corners of the union of the rectangles, each nudged into an open side."""
    nudge, found = 1e-4, []
    for x, z in sorted({(x, z) for r in rects for x in r[:2] for z in r[2:]}):
        near = [r for r in rects if r[0] - 1 <= x <= r[1] + 1 and r[2] - 1 <= z <= r[3] + 1]
        solid = [in_rects(near, x + sx_ * nudge, z + sz_ * nudge) for sx_, sz_ in SIDES]
        count = sum(solid)
        if count == 1:
            sx_, sz_ = SIDES[solid.index(True)]
            found.append((x - sx_ * nudge, z - sz_ * nudge, count, solid))
        elif count == 3:
            sx_, sz_ = SIDES[solid.index(False)]
            found.append((x + sx_ * nudge, z + sz_ * nudge, count, solid))
        elif count == 2 and solid[0] == solid[2]:
            for (sx_, sz_), filled in zip(SIDES, solid):
                if not filled:
                    found.append((x + sx_ * nudge, z + sz_ * nudge, count, solid))
    return found


def can_run(corner, dx, dz):
    """Whether a line through this corner can carry on past it in this direction."""
    if dx == 0 or dz == 0:
        return True

    def side(a, b):
        return 0 if a > 0 and b > 0 else 1 if a < 0 and b > 0 else 2 if a < 0 and b < 0 else 3

    ahead = not corner[3][side(dx, dz)]
    behind = not corner[3][side(-dx, -dz)]
    return (ahead or behind) if corner[2] == 3 else (ahead and behind)


def longest_view(rects, layout):
    """Longest clear line through any two corners, with its ends."""
    grid, points = ray_index(rects), corners(rects)
    inside = area_rects()
    inside += [span(layout["walls"][w], a, b) for w, a, b in layout["doors"] + layout["windows"]]
    inside += [gap_rect(layout, gap) for gap in layout["gaps"]]
    best, ends = 0, None
    for i, a in enumerate(points):
        for b in points[i + 1 :]:
            dx, dz = b[0] - a[0], b[1] - a[1]
            apart = math.hypot(dx, dz)
            if apart < 1 or apart > 300:
                continue
            dx, dz = dx / apart, dz / apart
            if not can_run(a, dx, dz) or not can_run(b, dx, dz):
                continue
            ahead = cast(grid, a[0], a[1], dx, dz)
            if ahead < apart - 1e-3:
                continue
            behind = cast(grid, a[0], a[1], -dx, -dz)
            if ahead + behind <= max(best, 90):
                continue
            mx, mz = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
            if any(r[0] <= mx <= r[1] and r[2] <= mz <= r[3] for r in inside):
                best = ahead + behind
                ends = (
                    (round(a[0] - dx * behind, 1), round(a[1] - dz * behind, 1)),
                    (round(a[0] + dx * ahead, 1), round(a[1] + dz * ahead, 1)),
                )
    return best, ends


class Walk:
    """Shortest walks for a body 5 studs wide, around the corners of everything in its way."""

    def __init__(self, boxes):
        half, nudge = BODY_HALF_WIDTH, 1e-4
        rects = sorted(
            {
                (b.low[0] - half, b.high[0] + half, b.low[2] - half, b.high[2] + half)
                for b in boxes
                if b.collides and b.low[1] < BODY_HEIGHT and b.high[1] > 0
            }
        )
        self.rects = rects
        self.grid = ray_index(rects)
        inside = area_rects()
        x0, x1 = min(r[0] for r in inside) - 4, max(r[1] for r in inside) + 4
        z0, z1 = min(r[2] for r in inside) - 4, max(r[3] for r in inside) + 4
        self.nodes = sorted(
            {
                (x, z)
                for r in rects
                for x in (r[0] - nudge, r[1] + nudge)
                for z in (r[2] - nudge, r[3] + nudge)
                if x0 < x < x1 and z0 < z < z1 and self.free((x, z))
            }
        )
        self.cells = {}
        for i, p in enumerate(self.nodes):
            self.cells.setdefault(self.cell(p), []).append(i)
        self.edges = [[] for _ in self.nodes]
        for i, p in enumerate(self.nodes):
            for j in self.near(p):
                if j > i and self.sees(p, self.nodes[j]):
                    length = math.dist(p, self.nodes[j])
                    self.edges[i].append((j, length))
                    self.edges[j].append((i, length))
        self.fields = {}

    @staticmethod
    def cell(p):
        return int(p[0] // 50), int(p[1] // 50)

    def near(self, p):
        a, b = self.cell(p)
        return [
            i
            for u in range(a - 2, a + 3)
            for v in range(b - 2, b + 3)
            for i in self.cells.get((u, v), ())
        ]

    def free(self, p):
        near = self.grid.get((int(p[0] // RAY_CELL), int(p[1] // RAY_CELL)), ())
        return not in_rects(near, *p)

    def sees(self, p, q):
        apart = math.dist(p, q)
        if apart < 1e-6:
            return True
        dx, dz = (q[0] - p[0]) / apart, (q[1] - p[1]) / apart
        return cast(self.grid, p[0], p[1], dx, dz, apart + 1) >= apart - 1e-6

    def field(self, start):
        """Walking distance from start to every node."""
        if start not in self.fields:
            found = {}
            queue = [
                (math.dist(start, self.nodes[i]), i)
                for i in self.near(start)
                if self.free(start) and self.sees(start, self.nodes[i])
            ]
            heapq.heapify(queue)
            while queue:
                length, i = heapq.heappop(queue)
                if i in found:
                    continue
                found[i] = length
                for j, step in self.edges[i]:
                    if j not in found:
                        heapq.heappush(queue, (length + step, j))
            self.fields[start] = found
        return self.fields[start]

    def distance(self, start, end):
        """Walking distance, or None if there is no way."""
        if not self.free(start) or not self.free(end):
            return None
        if math.dist(start, end) < 101 and self.sees(start, end):
            return math.dist(start, end)
        found = self.field(start)
        return min(
            (
                found[i] + math.dist(self.nodes[i], end)
                for i in self.near(end)
                if i in found and self.sees(self.nodes[i], end)
            ),
            default=None,
        )

    def gets_within(self, start, point, reach=6):
        if self.distance(start, point) is not None:
            return True
        for k in range(1, 9):
            for a in range(16):
                angle, r = a * math.pi / 8, reach * k / 8
                near = (point[0] + r * math.cos(angle), point[1] + r * math.sin(angle))
                if self.distance(start, near) is not None:
                    return True
        return False


def check_walking(boxes, layout, config, doorways, fail):
    """Returns (end to end distance, (seconds, spawn, room) of the slowest search)."""
    walk = Walk(boxes)
    length = walk.distance(*ENDS)
    if length is None:
        fail("there is no way from one end of the school to the other")
    else:
        seconds = length / config["sprint_speed"]
        low, high = END_TO_END_SECONDS
        if not low <= seconds <= high:
            fail("end to end takes %.1f s flat out, not %g to %g" % (seconds, low, high))

    for box in boxes:
        point = (box.centre[0], box.centre[2])
        for tag in box.tags:
            if tag in ("LockerPlate", "WallRunnable"):
                continue  # on a wall, where no body stands
            if tag in ("TaskSpot", "Locker"):
                reached = walk.gets_within(ENDS[0], point)
            else:
                reached = walk.distance(ENDS[0], point) is not None
            if not reached:
                fail("a 5-wide body cannot reach %s" % box.name)
    reached = [walk.nodes[i] for i in walk.field(ENDS[0])]
    for name, area in AREAS.items():
        for x0, x1, z0, z1 in area[5]:
            # The stubs too small to stand in are left out.
            if min(x1 - x0, z1 - z0) <= 2 * BODY_HALF_WIDTH:
                continue
            if not any(x0 < x < x1 and z0 < z < z1 for x, z in reached):
                fail("a 5-wide body cannot reach %s" % name)

    entrances = {}
    for rect, _, _ in passages(layout, doorways):
        middle = ((rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2)
        for name in rect_areas(rect):
            entrances.setdefault(name, []).append(middle)
    slowest = (0, None, None)
    spawns = [b for b in boxes if "StudentSpawn" in b.tags or "ChaserSpawn" in b.tags]
    for box in spawns:
        start = (box.centre[0], box.centre[2])
        for room in named_rooms():
            if in_rects(AREAS[room][5], *start):
                continue
            ways = [walk.distance(start, door) for door in entrances.get(room, [])]
            ways = [w for w in ways if w is not None]
            if not ways:
                fail("there is no way from %s to %s" % (box.name, room))
                continue
            seconds = min(ways) / config["walk_speed"]
            slowest = max(slowest, (seconds, box.name, room))
    if slowest[0] >= ROOM_SEARCH_SECONDS:
        fail("it takes %.1f s to walk to %s from %s" % (slowest[0], slowest[2], slowest[1]))
    return length, slowest


def check_jukes(walk_blockers, layout, doorways, fail):
    """Each kind of juke spot exists."""

    def clear(rect):
        return not any(volume_inside(b, column(rect, 0, BODY_HEIGHT)) > EPS for b in walk_blockers)

    for room, index in TABLE_LOOPS:
        x0, x1, z0, z1 = layout["tables"][room][index - 1]
        w = 2 * BODY_HALF_WIDTH
        ring = (
            (x0 - w, x1 + w, z0 - w, z0),
            (x0 - w, x1 + w, z1, z1 + w),
            (x0 - w, x0, z0, z1),
            (x1, x1 + w, z0, z1),
        )
        if not all(clear(side) for side in ring):
            fail("there is no way round table %s%d" % (room, index))
    for loop in HALL_LOOPS:
        for (ax, az), (bx, bz) in zip(loop, loop[1:] + loop[:1]):
            h = BODY_HALF_WIDTH
            if not clear((min(ax, bx) - h, max(ax, bx) + h, min(az, bz) - h, max(az, bz) + h)):
                fail("the hallway loop is blocked between %s and %s" % ((ax, az), (bx, bz)))
        middle = (sum(p[0] for p in loop) / len(loop), sum(p[1] for p in loop) / len(loop))
        inner = (middle[0] - 20, middle[0] + 20, middle[1] - 20, middle[1] + 20)
        if clear(inner):
            fail("the hallway loop at %s goes round nothing" % (middle,))
    for room in TWO_DOOR_ROOMS:
        if sum(room in rect_areas(way[0]) for way in passages(layout, doorways)) != 2:
            fail("%s is not a two-doorway room" % room)


def slope_steepest(config):
    """In degrees. Roblox applies a walking speed along a slope, so over the ground the cosine is left."""
    return math.degrees(math.acos(SLOPE_LEAST_SPEED / config["sprint_speed"]))


def check_stairs(boxes, config, fail):
    named = {b.name: b for b in boxes}
    gallery = named.get("Gallery")
    if not gallery:
        fail("there is no gallery")
        return
    for side in STAIRS:
        steps = sorted(
            (b for b in boxes if b.name.startswith("Stair_%s_" % side)),
            key=lambda b: b.low[2],
        )
        if len(steps) != STAIR_STEPS:
            fail("the %s stair has %d steps, not %d" % (side, len(steps), STAIR_STEPS))
        top, at = 0, None
        for step in steps:
            if abs(step.low[1]) > EPS:
                fail("%s does not stand on the floor" % step.name)
            if step.collides or step.props.get("CanTouch") is not False:
                fail("%s must not collide or be touched" % step.name)
            if step.props.get("CanQuery") is False:
                fail("%s is ignored by rays" % step.name)
            if abs(step.high[1] - top - STAIR_RISE) > EPS:
                fail("%s rises %g" % (step.name, step.high[1] - top))
            if at is not None and abs(step.low[2] - at) > 1e-3:
                fail("%s does not follow the step before it" % step.name)
            top, at = step.high[1], step.high[2]
        if not steps or abs(top - gallery.high[1]) > EPS or abs(at - gallery.low[2]) > 1e-3:
            fail("the %s stair does not reach the gallery" % side)
        check_slope(boxes, side, steps, gallery, config, fail)
    if gallery.low[1] < GALLERY_HEADROOM:
        fail("there is only %g under the gallery" % gallery.low[1])


def check_slope(boxes, side, steps, gallery, config, fail):
    """What a body walks on touches the front edge of every step, and has no lip, gap or hollow."""
    named = {b.name: b for b in boxes if b.group == "Slopes"}
    slope, landing = named.get("Slope_%s" % side), named.get("Landing_%s" % side)
    if not slope or not landing or not steps:
        fail("the %s stair has no slope to walk on" % side)
        return
    for box in (slope, landing):
        if not box.collides or box.transparency != 1:
            fail("%s must collide and be invisible" % box.name)
        if box.props.get("CanQuery") is False:
            fail("%s is ignored by rays, which look for the floor" % box.name)
        if box.tags:
            fail("%s has a tag, and is no wall to run on" % box.name)
        if any(abs(box.low[n] - v) > EPS for n, v in ((0, steps[0].low[0]), (1, 0))):
            fail("%s does not start where the steps do" % box.name)
        if abs(box.high[0] - steps[0].high[0]) > EPS:
            fail("%s is not as wide as the steps" % box.name)
    if slope.class_name != "WedgePart":
        fail("%s is not a wedge" % slope.name)
    angle = math.degrees(math.atan2(slope.size[1], slope.size[2]))
    if angle > slope_steepest(config):
        fail(
            "%s rises at %.1f degrees, over %.1f: a sprinter would drop below %g studs/s"
            % (slope.name, angle, slope_steepest(config), SLOPE_LEAST_SPEED)
        )

    # The top of the slope and the landing is the gallery's floor, with no gap on the way.
    if abs(slope.high[2] - landing.low[2]) > 1e-3 or abs(landing.high[2] - gallery.low[2]) > 1e-3:
        fail("the %s slope, landing and gallery do not meet" % side)
    if any(abs(box.high[1] - gallery.high[1]) > EPS for box in (slope, landing)):
        fail("the %s slope or landing is not level with the gallery" % side)

    # Solid just under the front edge of every step and just over the floor at its foot, and open just
    # over them. The last step's edge is where the landing starts.
    x = slope.centre[0]
    edges = [(slope.low[2], 0)] + [(step.low[2], step.high[1]) for step in steps]
    for z, y in edges:
        near = 0.02
        if any(b.contains(x, y + near, z) for b in (slope, landing)):
            fail("%s is above the step edge at z %g" % (slope.name, z))
        if y and not any(b.contains(x, y - near, z + near) for b in (slope, landing)):
            fail("%s is under the step edge at z %g" % (slope.name, z))
    # Nothing hollow under it, where a body or an item could fall in.
    for z in frange(slope.low[2], landing.high[2], 0.1):
        surface = min((z - slope.low[2]) * slope.size[1] / slope.size[2], slope.size[1])
        for part_of in (0.02, 0.5, 0.98):
            if surface > 0.1 and not any(b.contains(x, surface * part_of, z) for b in (slope, landing)):
                fail("%s is hollow at z %g" % (slope.name, z))
                return
    # Room for a body all the way up, and to run up to its foot.
    clear = [(slope.low[0], slope.high[0], EPS, BODY_HEIGHT, slope.low[2] - SLOPE_RUN_UP, slope.low[2])]
    for z in frange(slope.low[2], landing.high[2], 0.7):
        surface = min((z - slope.low[2]) * slope.size[1] / slope.size[2], slope.size[1])
        clear.append((slope.low[0], slope.high[0], surface + 0.5, surface + BODY_HEIGHT, z - 0.1, z + 0.1))
    for box in boxes:
        if box.collides and box not in (slope, landing) and any(reaches_into(box, c) for c in clear):
            fail("%s is in the way on the %s stair" % (box.name, side))


def check_plates(boxes, fail):
    """Every locker point has its own number, on a plate at eye level right behind it."""
    plates = [b for b in boxes if "LockerPlate" in b.tags]
    lockers = [b for b in boxes if "Locker" in b.tags]
    numbers = [b.attributes.get("Number") for b in lockers]
    if len(set(numbers)) != len(numbers) or None in numbers:
        fail("the lockers do not each have a number of their own")
    for locker in lockers:
        text = "%s %s" % (locker.attributes.get("Number"), locker.attributes.get("Symbol"))
        found = [p for p in plates if p.text()[0] == text]
        if len(found) != 1:
            fail("%d plates say %s, not 1" % (len(found), text))
            continue
        plate = found[0]
        if plate.low[1] < 4 - EPS or plate.high[1] > 5 + EPS:
            fail("%s is not 4 to 5 studs up" % plate.name)
        apart = [locker.centre[n] - plate.centre[n] for n in (0, 2)]
        faces = {"Front": (0, -1), "Back": (0, 1), "Left": (-1, 0), "Right": (1, 0)}
        out = faces[plate.text()[1]]
        ahead = apart[0] * out[0] + apart[1] * out[1]
        if not 0 < ahead < 0.5 or math.hypot(*apart) > 0.5 or abs(plate.centre[1] - locker.centre[1]) > EPS:
            fail("%s does not face %s" % (plate.name, locker.name))


def check_decor(boxes, layout, config, doorways, grid, fail):
    """Signs, murals and restroom doors, and whether each landmark can be seen over."""
    named = {b.name: b for b in boxes if b.group == "Landmarks"}
    for name in layout["landmarks"]:
        box = named.get(name)
        if not box:
            fail("the landmark %s is missing" % name)
        elif name in SEE_OVER and box.high[1] >= config["eye_height"]:
            fail("%s blocks the view, and should be seen over" % name)
        elif name not in SEE_OVER and box.high[1] <= config["eye_height"]:
            fail("%s can be seen over, and should block the view" % name)

    wanted = list(layout["murals"]) + ["Restroom_%d" % (i + 1) for i in range(len(RESTROOM_DOORS))]
    for name in wanted:
        if name not in named:
            fail("%s is missing" % name)
    for name, mural in layout["murals"].items():
        if name in named and named[name].text()[0] != mural[5]:
            fail("%s does not say %s" % (name, mural[5]))

    signs = [b for b in boxes if b.name.startswith("Sign_")]
    expected = 0
    for wall, a, b in doorways:
        for room, axis, plane, out in doorway_sides(layout, wall, a, b):
            expected += 1
            along, across = (0, 2) if axis == "x" else (2, 0)
            face = {("x", -1): "Front", ("x", 1): "Back", ("z", -1): "Left", ("z", 1): "Right"}
            if not any(
                s.text() == (AREAS[room][1], face[(axis, out)])
                and abs(s.centre[along] - (a + b) / 2) < 1e-3
                and abs((s.low[across] if out > 0 else s.high[across]) - plane) < 1e-3
                and abs(s.low[1] - SIGN_BOTTOM) < 1e-3
                for s in signs
            ):
                fail("no %s sign over its doorway %g to %g in %s" % (room, a, b, wall))
    if len(signs) != expected:
        fail("there are %d signs, not %d" % (len(signs), expected))

    # Every panel lies on a solid wall, across its whole width, with open air in front.
    for box in named.values():
        if box.collides or box.name.startswith("Stair_"):
            continue
        if box.name.startswith("Gallery_"):
            continue
        axis = 0 if box.size[0] < box.size[2] else 2
        along = 2 - axis
        for t in frange(box.low[along], box.high[along], 0.5):
            for y in (box.low[1] + 0.25, box.high[1] - 0.25):
                sides = []
                for depth in (box.low[axis] - 0.02, box.high[axis] + 0.02):
                    x, z = (depth, t) if axis == 0 else (t, depth)
                    sides.append(grid.hit(x, y, z))
                if sides.count(True) != 1:
                    fail("%s is not flat on a wall" % box.name)
                    break
            else:
                continue
            break


def thickness(box, layout):
    """Across the wall, so that a short piece beside an opening is not taken for a thin wall."""
    rect = layout["walls"].get(box.name.rsplit("_", 1)[0])
    if rect:
        return box.size[2] if runs_along(rect) == "x" else box.size[0]
    return min(box.size[0], box.size[2])


def check_walls(boxes, layout, config, grid, fail):
    """Walls are filled, thick enough and flush, and nothing leads out of the school."""
    group = lambda *names: [b for b in boxes if b.group in names]
    filled = group("Walls", "Lockers", "Windows")
    lines = dict(layout["walls"], LockerDivider=DIVIDER)
    for index, bank in enumerate(layout["banks"], 1):
        lines["Backing_%s_%d" % (bank[0], index)] = bank[4]
    for name, rect in lines.items():
        holes = [
            column(span(rect, a, b), 0, DOOR_HEIGHT) for w, a, b in layout["doors"] if w == name
        ]
        holes += [
            column(span(rect, a, b), 0, config["gap_height"])
            for _, w, a, b in layout["gaps"]
            if w == name
        ]
        area = column(rect, 0, TALL_HEIGHT if name in TALL_WALLS else WALL_HEIGHT)
        near = [p for p in filled if reaches_into(p, area)]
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
                    hole = any(all(h[2 * n] < m[n] < h[2 * n + 1] for n in range(3)) for h in holes)
                    if (
                        not hole
                        and not any(p.contains(*m) for p in near)
                        and min(x1 - x0, y1 - y0, z1 - z0) > EPS
                    ):
                        missing.append(m)
        if missing:
            fail("wall %s has a hole near (%g, %g, %g)" % ((name,) + missing[0]))

    walls = group("Walls")
    for box in walls:
        if thickness(box, layout) < 2 - EPS:
            fail("%s is under 2 studs thick" % box.name)
        for name, area in AREAS.items():
            if box.name in layout["full"] or box.name == "LockerDividerTop":
                continue
            for rect in area[5]:
                if volume_inside(box, column(rect, 0, TALL_HEIGHT)) > EPS:
                    fail("%s sticks into %s" % (box.name, name))
    # Halls keep their width, and nothing sticks into them.
    for name, width in HALL_WIDTHS.items():
        x0, x1, z0, z1 = AREAS[name][5][0]
        across = min(x1 - x0, z1 - z0)
        if across != width:
            fail("hall %s is %g wide, not %g" % (name, across, width))
    for name, area in AREAS.items():
        if area[2] != "hall":
            continue
        for rect in area[5]:
            for box in boxes:
                if box.collides and reaches_into(box, column(rect)):
                    fail("%s sticks into hall %s" % (box.name, name))

    areas = [(name, rect) for name, area in AREAS.items() for rect in area[5]]
    for i, (a, p) in enumerate(areas):
        for b, q in areas[i + 1 :]:
            if min(p[1], q[1]) - max(p[0], q[0]) > EPS and min(p[3], q[3]) - max(p[2], q[2]) > EPS:
                fail("areas %s and %s overlap" % (a, b))

    openings = [(wall_rect(layout, w), a, b, DOOR_HEIGHT) for w, a, b in layout["doors"]]
    openings += [
        (wall_rect(layout, w), a, b, config["gap_height"]) for _, w, a, b in layout["gaps"]
    ]
    openings = [(span(rect, a, b), top) for rect, a, b, top in openings]
    front_grid = Grid(group("Walls", "Lockers", "Windows"))
    insides = [rect for _, rect in areas]
    for name, (x0, x1, z0, z1) in areas:
        sides = (("x", z0, 1, x0, x1), ("x", z1, -1, x0, x1))
        sides += (("z", x0, 1, z0, z1), ("z", x1, -1, z0, z1))
        for axis, plane, into, start, end in sides:
            bad = None
            for t in frange(start, end, 0.5):
                behind, front = plane - into * 0.01, plane + into * 0.01
                bx, bz = (t, behind) if axis == "x" else (behind, t)
                fx, fz = (t, front) if axis == "x" else (front, t)
                if in_rects(insides, bx, bz):
                    continue  # this edge only joins two parts of an area
                for y in (1, 5, 12):
                    open_here = any(y < top and in_rects([r], bx, bz) for r, top in openings)
                    if open_here:
                        continue
                    if not front_grid.hit(bx, y, bz) or front_grid.hit(fx, y, fz):
                        bad = bad or (t, y)
            if bad:
                fail(
                    "%s has a lip, recess or hole at %s=%g, near %g, height %g"
                    % (name, "z" if axis == "x" else "x", plane, bad[0], bad[1])
                )


def whole_piers(walls):
    """Joins the stretches that a wall piece was split into."""
    pieces = {}
    for box in walls:
        pieces.setdefault(re.sub(r"(_\d\d)[a-c]$", r"\1", box.name), []).append(box)
    whole = []
    for found in pieces.values():
        low = [min(b.low[n] for b in found) for n in range(3)]
        high = [max(b.high[n] for b in found) for n in range(3)]
        joined = Span((low[0], high[0], low[1], high[1], low[2], high[2]))
        joined.size = [h - v for v, h in zip(low, high)]
        whole.append(joined)
    return whole


def check_jambs(boxes, layout, fail):
    """Checks the collision beside every door, and returns the wall pieces that it stands in for."""
    walls = [b for b in boxes if b.group == "Walls"]
    collision = [b for b in boxes if b.group == "Collision"]
    colliding = [b for b in boxes if b.collides]

    def axes(wall):
        return (0, 2) if runs_along(layout["walls"][wall]) == "x" else (2, 0)

    def edges_of(wall, box):
        axis = axes(wall)[0]
        return [
            edge
            for name, a, b in layout["doors"]
            if name == wall
            for edge in (a, b)
            if min(abs(box.low[axis] - edge), abs(box.high[axis] - edge)) < EPS
        ]

    jambs = []
    for wall, a, b in layout["doors"]:
        axis = axes(wall)[0]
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
        doorway = column(span(layout["walls"][wall], a, b), 0, DOOR_HEIGHT)
        for box in colliding:
            if volume_inside(box, doorway) > EPS:
                fail("%s narrows the doorway at %g to %g in %s" % (box.name, a, b, wall))

    for box in walls:
        if not box.collides:
            wall = box.name.rsplit("_", 1)[0]
            if box.size[axes(wall)[0]] > JAMB_CHAMFER + EPS:
                fail("%s does not collide and is longer than JAMB_CHAMFER" % box.name)

    # What a body meets must be exactly: nothing outside the pier, and inside it each open face cut
    # back at the door edge and sloping out to the full thickness. A face with a wall right behind
    # it is not open, and stays whole.
    joined = whole_piers(walls)
    for pier in jambs:
        wall = pier.name.rsplit("_", 1)[0]
        axis, across = axes(wall)
        edges = edges_of(wall, pier)
        # Two doors on a narrow pier share it.
        whole = next(
            w for w in joined if all(overlap(w, pier, n) > EPS for n in range(3))
        )
        length = min(JAMB_CHAMFER, whole.size[axis] / len(edges_of(wall, whole)))
        if abs(pier.size[axis] - length) > EPS:
            fail("%s is %g long, not %g" % (pier.name, pier.size[axis], length))
        low, high = pier.low[across], pier.high[across]
        near = [p for p in colliding if all(overlap(p, pier, n) > EPS for n in range(3))]

        def behind(t, depth):
            point = [0, 1, 0]
            point[axis], point[across] = t, depth
            return any(w.contains(*point) for w in walls if w is not pier)

        # How far from the edge each face has no other wall standing against it.
        edge = edges[0]
        into = 1 if abs(pier.low[axis] - edge) < EPS else -1
        opened = []
        for depth in (low - 0.01, high + 0.01):
            covered = [d for d in frange(0, length, 0.25) if behind(edge + into * d, depth)]
            opened.append(covered[0] - 0.125 if covered else length)
        wrong = None
        for t in frange(pier.low[axis], pier.high[axis], 0.25):
            cuts = [JAMB_DEPTH / JAMB_CHAMFER * max(0, o - abs(t - edge)) for o in opened]
            first, last = low + cuts[0], high - cuts[1]
            for u in frange(low, high, 0.1):
                for y in (0.1, 2.6, 5.1, 9.1, pier.high[1] - 0.1):
                    point = [0, y, 0]
                    point[axis], point[across] = t, u
                    if any(p.contains(*point) for p in near) != (first < u < last):
                        wrong = wrong or tuple(point)
        if wrong:
            fail("the collision of %s is not the jamb slope at (%g, %g, %g)" % ((pier.name,) + wrong))

    for box in collision:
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
    for a, b in near_pairs(colliding, 0):
        if "Collision" in (a.group, b.group) and all(overlap(a, b, n) > EPS for n in range(3)):
            fail("%s overlaps %s" % (a.name, b.name))
    for box in walls:
        # Vision and grab rays must stop at what can be seen.
        if box.props.get("CanQuery") is False:
            fail("%s is ignored by rays" % box.name)
    return jambs


def check_gaps(boxes, layout, config, fail):
    colliding = [b for b in boxes if b.collides]
    height = config["gap_height"]

    if len(layout["gaps"]) != GAP_COUNT:
        fail("there are %d low gaps, not %d" % (len(layout["gaps"]), GAP_COUNT))

    # Find the holes in the parts themselves: clear at floor level but not as tall as a doorway.
    found = set()
    for wall, rect in dict(layout["walls"], LockerDivider=DIVIDER).items():
        doors = through_runs(colliding, rect, 0, DOOR_HEIGHT)
        for a, b in through_runs(colliding, rect, 0, height):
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
        for box in colliding:
            if volume_inside(box, hole) > EPS:
                fail("%s is blocked below %g by %s" % (name, height, box.name))
        # Filled from the top of the hole to the roof.
        above = column(rect, height, WALL_HEIGHT)
        filled = sum(volume_inside(box, above) for box in colliding)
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
                marked = any(t in box.tags for t in ("StudentSpawn", "ChaserSpawn", "TaskSpot"))
                flat = column(footprint(box), 0, BODY_HEIGHT)
                blocks = box.collides and volume_inside(box, lane) > EPS
                if blocks or (marked and volume_inside(Span(flat), lane) > EPS):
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
        dark = [round(c / 255, 6) for c in GAP_EDGE_COLOUR]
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


def volume_inside(box, area):
    """How much of a part lies inside (x0, x1, y0, y1, z0, z1)."""
    total = 1
    for n in range(3):
        total *= max(0, min(box.high[n], area[2 * n + 1]) - max(box.low[n], area[2 * n]))
    return total


def near_pairs(boxes, reach):
    """Every pair of boxes that are within `reach` of each other along x."""
    ordered = sorted(boxes, key=lambda b: b.low[0])
    for i, a in enumerate(ordered):
        for b in ordered[i + 1 :]:
            if b.low[0] > a.high[0] + reach:
                break
            yield a, b


def check_facings(spawns, grid, eye, fail):
    """Every spawn looks at least FACING_CLEAR studs before it meets something, at eye height."""
    for spawn in spawns:
        # A part's front is the reverse of its back vector, the third column of its rotation.
        ahead = math.atan2(-spawn.rotation[2][2], -spawn.rotation[0][2])
        for degrees in range(-FACING_SPREAD, FACING_SPREAD + 1):
            angle = ahead + math.radians(degrees)
            dx, dz = math.cos(angle), math.sin(angle)
            for n in range(FACING_CLEAR * 4 + 1):
                if grid.hit(spawn.centre[0] + dx * n / 4, eye, spawn.centre[2] + dz * n / 4):
                    fail("%s faces something %.2f studs away" % (spawn.name, n / 4))
                    break
            else:
                continue
            break


def check_wall_runs(boxes, layout, fail):
    """Every wall to run on is one solid block from the floor, long, with its landing in sight."""
    tagged = sorted(b.name for b in boxes if "WallRunnable" in b.tags)
    if tagged != sorted(layout["wall_runs"]):
        fail("WallRunnable is on %s, not %s" % (tagged, sorted(layout["wall_runs"])))
    solid = [b for b in boxes if b.collides]
    for box in boxes:
        if "WallRunnable" not in box.tags or box.name not in layout["wall_runs"]:
            continue
        into = layout["wall_runs"][box.name]
        if box.class_name != "Part" or not box.collides or abs(box.low[1]) > EPS:
            fail("%s is not a solid block from the floor" % box.name)
        if box.size[0] < WALL_RUN_LEAST:
            fail("%s is %g long, under %g" % (box.name, box.size[0], WALL_RUN_LEAST))
        face = box.high[2] if into > 0 else box.low[2]
        near, far = sorted((face, face + into * WALL_RUN_CLEAR))
        # Short of the ends by a wall's thickness, where the walls of a corner stand.
        area = (box.low[0] + 2, box.high[0] - 2, 0, BODY_HEIGHT, near, far)
        for other in solid:
            if other is not box and reaches_into(other, area):
                fail("%s stands within %g in front of %s" % (other.name, WALL_RUN_CLEAR, box.name))


def check_parts(boxes, layout, config):
    """Returns (failures, measurements)."""
    failures = []
    fail = failures.append

    def group(*names):
        return [b for b in boxes if b.group in names]

    solid = group("Walls", "Lockers", "Tables", "Windows", "Roof")
    solid += [b for b in group("Landmarks", "Slopes") if b.collides]
    steps = [b for b in group("Landmarks") if b.name.startswith("Stair_")]
    colliding = [b for b in boxes if b.collides]

    for box in boxes:
        if box.props.get("Anchored") is not True:
            fail("%s is not anchored" % box.name)
    jambs = check_jambs(boxes, layout, fail)
    # What is seen: the jamb pieces and the steps are, though other parts are what a body meets.
    hidden = ("Collision", "Slopes")
    grid = Grid([b for b in boxes if b.group not in hidden and (b.collides or b in jambs + steps)])
    for box in group("Walls", "Lockers", "Tables", "Windows", "Roof"):
        if not box.collides and box not in jambs:
            fail("%s does not collide" % box.name)
    for box in boxes:
        if box.group not in ("Collision", "Markers") and box.rotation != [
            [1, 0, 0],
            [0, 1, 0],
            [0, 0, 1],
        ]:
            fail("%s is rotated; only collision parts and markers may be" % box.name)
    decor = ("Mural_", "Sign_", "Restroom_", "Gallery_", "LockerPlate_")
    for box in group("Landmarks"):
        if not box.name.startswith(decor) and box not in steps and not box.collides:
            fail("%s does not collide" % box.name)
    flat = [b for b in group("Landmarks") if b.name.startswith(decor)]
    for box in group("Colours", "Markers") + flat:
        if any(box.props.get(key) is not False for key in ("CanCollide", "CanQuery", "CanTouch")):
            fail("%s must not collide, be queried or be touched" % box.name)
    for box in group("Markers"):
        if box.transparency != 1:
            fail("%s is visible" % box.name)

    # Overlaps and hairline gaps between solid parts.
    for a, b in near_pairs(solid, 1):
        amounts = [overlap(a, b, axis) for axis in range(3)]
        if all(v > EPS for v in amounts):
            fail("%s overlaps %s" % (a.name, b.name))
        for axis in range(3):
            others = [amounts[n] for n in range(3) if n != axis]
            if -1 < amounts[axis] < -1e-3 and all(v > EPS for v in others):
                fail("%s and %s leave a %.3f gap" % (a.name, b.name, -amounts[axis]))

    # Faces that point the same way in the same plane flicker where they overlap.
    for a, b in near_pairs([b for b in boxes if b.transparency < 1], 0):
        for axis in range(3):
            others = [n for n in range(3) if n != axis]
            if not all(overlap(a, b, n) > EPS for n in others):
                continue
            if abs(a.low[axis] - b.low[axis]) < EPS or abs(a.high[axis] - b.high[axis]) < EPS:
                fail("%s and %s have overlapping faces" % (a.name, b.name))

    check_walls(boxes, layout, config, grid, fail)

    # Each coloured area has bands of its own colour.
    for name, area in AREAS.items():
        if area[3]:
            bands = [b for b in group("Colours") if b.name.startswith("Band_%s_" % name)]
            wanted = [round(c / 255, 6) for c in COLOURS[area[3]]]
            if not bands or any(b.props.get("Color") != wanted for b in bands):
                fail("%s does not have bands of its own colour" % name)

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

    doorways = check_doorways(colliding, layout, fail)

    panes = group("Windows")
    for room, area in AREAS.items():
        if area[2] != "room":
            continue
        x0, x1, z0, z1 = area[5][0]
        count = sum(
            1
            for p in panes
            if min(p.high[0], x1 + 2) - max(p.low[0], x0 - 2) > EPS
            and min(p.high[2], z1 + 2) - max(p.low[2], z0 - 2) > EPS
        )
        wanted = 1 if room in CLASSROOMS else 0
        if count != wanted:
            fail("room %s has %d windows, not %d" % (room, count, wanted))

    check_gaps(boxes, layout, config, fail)
    check_wall_runs(boxes, layout, fail)
    check_stairs(boxes, config, fail)
    check_decor(boxes, layout, config, doorways, grid, fail)
    check_plates(boxes, fail)
    check_jukes(
        [b for b in colliding if b.low[1] < BODY_HEIGHT], layout, doorways, fail
    )

    # Markers.
    tagged = {}
    for box in boxes:
        for tag in box.tags:
            tagged.setdefault(tag, []).append(box)
    for tag, count in TAG_COUNTS.items():
        if len(tagged.get(tag, [])) != count:
            fail("%d parts are tagged %s, not %d" % (len(tagged.get(tag, [])), tag, count))
    students = tagged.get("StudentSpawn", [])
    chasers = tagged.get("ChaserSpawn", [])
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
            elif a.zone != b.zone and apart < ZONE_SEPARATION:
                fail(
                    "spawn zones %s and %s are %.1f apart, under %g"
                    % (a.zone, b.zone, apart, ZONE_SEPARATION)
                )
    zones = {b.zone for b in students}
    if None in zones or len(zones) != config["student_zones"]:
        fail("there are %d student spawn zones, not %g" % (len(zones), config["student_zones"]))

    distances = []
    opaque = Grid([b for b in solid if b.transparency == 0] + steps)
    eye = config["eye_height"]
    check_facings(students + chasers, Grid([b for b in solid if b.collides or b in jambs]), eye, fail)
    for chaser in chasers:
        if chaser.class_name != "SpawnLocation" or chaser.props.get("Neutral") is not True:
            fail("%s is not a neutral SpawnLocation" % chaser.name)
        if chaser.props.get("Duration") != 0:
            fail("%s gives a forcefield" % chaser.name)
    for chaser in chasers:
        for student in students:
            ax, az = student.centre[0], student.centre[2]
            bx, bz = chaser.centre[0], chaser.centre[2]
            distance = math.hypot(bx - ax, bz - az)
            distances.append(distance)
            for least in (80, config["chaser_distance"]):
                if distance < least:
                    fail(
                        "%s is %.1f from %s, under %g"
                        % (student.name, distance, chaser.name, least)
                    )
                    break
            steps = int(distance * 4) + 1
            if not any(
                opaque.hit(ax + (bx - ax) * n / steps, eye, az + (bz - az) * n / steps)
                for n in range(steps + 1)
            ):
                fail("%s can see %s: no wall between them" % (student.name, chaser.name))

    closed, closed_ends = longest_view(view_blockers(boxes, config, False), layout)
    through, through_ends = longest_view(view_blockers(boxes, config, True), layout)
    for label, length, ends, limit in (
        ("view with the gaps closed", closed, closed_ends, SIGHT_LIMIT),
        ("view through the gaps", through, through_ends, GAP_SIGHT_LIMIT),
    ):
        if length > limit:
            fail("a %s is %.2f long, over %g: %s" % (label, length, limit, ends))

    length, slowest = check_walking(boxes, layout, config, doorways, fail)

    measures = {
        "longest view with the gaps closed": "%.2f studs, %s to %s" % ((closed,) + closed_ends),
        "longest view through the gaps": "%.2f studs, %s to %s" % ((through,) + through_ends),
        "end to end": "%.1f studs, %.2f s flat out, %.2f s with build-up"
        % (
            length or 0,
            (length or 0) / config["sprint_speed"],
            (length or 0) / config["sprint_speed"] + 0.3125,
        ),
        "slowest spawn to room": "%.1f s walking, %s to %s" % slowest,
        "student to chaser": "%.2f to %.2f studs" % (min(distances), max(distances))
        if distances
        else "no spawns",
        "narrowest wall": "%g studs" % min(thickness(b, layout) for b in group("Walls")),
        "parts": "%d (%s)"
        % (len(boxes), ", ".join("%s %d" % (name, len(group(name))) for name in FILES)),
    }
    return failures, measures


def check_lobby(boxes, config):
    """The waiting room's own checks, as it is no part of the school. Returns the failures."""
    failures = []
    fail = failures.append
    for box in boxes:
        if box.props.get("Anchored") is not True:
            fail("%s is not anchored" % box.name)

    # Closed: something solid all over the floor, the ceiling and the four sides.
    walls = Grid([b for b in boxes if b.collides])
    x0, x1, z0, z1 = WAITING_ROOM
    xs, ys, zs = frange(x0, x1, 1), frange(0, WALL_HEIGHT, 1), frange(z0, z1, 1)
    sides = {
        "floor": [(x, -0.5, z) for x in xs for z in zs],
        "ceiling": [(x, WALL_HEIGHT + 0.5, z) for x in xs for z in zs],
        "west side": [(x0 - 0.5, y, z) for y in ys for z in zs],
        "east side": [(x1 + 0.5, y, z) for y in ys for z in zs],
        "north side": [(x, y, z0 - 0.5) for x in xs for y in ys],
        "south side": [(x, y, z1 + 0.5) for x in xs for y in ys],
    }
    for name, points in sides.items():
        if not all(walls.hit(*point) for point in points):
            fail("the lobby's %s has a hole" % name)

    pads = [b for b in boxes if "LobbySpawn" in b.tags]
    if len(pads) != WAITING_PADS:
        fail("the lobby has %d pads, not %d" % (len(pads), WAITING_PADS))
    for pad in pads:
        if pad.class_name != "SpawnLocation" or pad.props.get("Neutral") is not True:
            fail("%s is not a neutral SpawnLocation" % pad.name)
        if pad.props.get("Duration") != 0:
            fail("%s gives a forcefield" % pad.name)
        if not (x0 <= pad.low[0] and pad.high[0] <= x1 and z0 <= pad.low[2] and pad.high[2] <= z1):
            fail("%s is not inside the lobby" % pad.name)
    for i, a in enumerate(pads):
        for b in pads[i + 1 :]:
            apart = math.hypot(max(0, -overlap(a, b, 0)), max(0, -overlap(a, b, 2)))
            if apart < 4 - EPS:
                fail("%s and %s are %g apart, under 4" % (a.name, b.name, apart))
    check_facings(pads, walls, config["eye_height"], fail)
    if sum("LobbySign" in b.tags for b in boxes) != 1:
        fail("the lobby does not have one sign")
    return failures


# ---------------------------------------------------------------------------
# Picture

SCALE = 6
LEFT, TOP = 30, 100
MIN_X, MIN_Z = -76, -74
PLAN_WIDTH, PLAN_HEIGHT = 356 * SCALE, 350 * SCALE
LEGEND_X = LEFT + PLAN_WIDTH + 30
LEGEND_WIDTH = 390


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

    def text(self, x, y, value, size=16, anchor="middle", bold=False, colour="#000000", halo=True):
        """x and y are picture pixels; y is the middle of the line."""
        width = len(value) * size * (0.64 if bold else 0.56)
        left = x - {"middle": width / 2, "start": 0, "end": width}[anchor]
        self.labels.append((value, (left, left + width, y - size / 2, y + size / 2)))
        extra = ' font-weight="bold"' if bold else ""
        escaped = value.replace("&", "&amp;").replace("<", "&lt;")
        place = 'x="%g" y="%g" font-size="%d" text-anchor="%s"%s' % (
            number(x),
            number(y + size * 0.35),
            size,
            anchor,
            extra,
        )
        if halo:
            # A pale edge behind the letters, drawn first so every viewer shows it the same.
            self.items.append(
                '<text %s fill="#ffffff" stroke="#ffffff" stroke-width="3" '
                'stroke-linejoin="round">%s</text>' % (place, escaped)
            )
        self.items.append('<text %s fill="%s">%s</text>' % (place, colour, escaped))

    def collisions(self):
        found = []
        for i, (a, p) in enumerate(self.labels):
            for b, q in self.labels[i + 1 :]:
                if p[0] < q[1] and q[0] < p[1] and p[2] < q[3] and q[2] < p[3]:
                    found.append("labels '%s' and '%s' overlap" % (a, b))
        return found

    def disc(self, x, y, value, fill, radius=10, size=14):
        self.raw(
            '<circle cx="%g" cy="%g" r="%g" fill="%s" stroke="#ffffff"/>'
            % (number(x), number(y), radius, fill)
        )
        self.text(x, y, value, size, bold=True, colour="#ffffff", halo=False)

    def juke(self, x, y, value):
        self.disc(x, y, value, "#cc0077", 12, 15)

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
            '<path d="M%g %g l13 23 h-26 z" fill="#c00000" stroke="#000000"/>'
            % (number(x), number(y - 13))
        )

    def task(self, x, y):
        self.raw(
            '<path d="M%g %g l7 7 -7 7 -7 -7 z" fill="#ffffff" stroke="#000000" '
            'stroke-width="1.5"/>' % (number(x), number(y - 7))
        )

    def locker_marker(self, x, y):
        self.raw(
            '<circle cx="%g" cy="%g" r="4" fill="#000000" stroke="#ffffff"/>'
            % (number(x), number(y))
        )


# Where the picture puts each juke and gap label, in studs. Move these if a label is covered.
GAP_LABEL_OFFSET = 6
ZONE_LABELS = {1: (3, -62), 2: (-50, 94), 3: (237, 228), 4: (222, 130)}  # zone: (x, z)
CHASER_LABELS = {1: (168, -3), 2: (104, 115)}
NOTE_LABELS = (("gallery", -37, 123), ("stairs", -37, 105))


def draw(boxes, layout, config):
    """The top-down picture, drawn from the generated parts."""
    picture = Picture()
    picture.text(LEFT, 26, "The school", 30, "start", True)
    picture.text(
        LEFT,
        55,
        "Top-down, north up. The numbers inside each area count its ways out.",
        17,
        "start",
    )

    for area in AREAS.values():
        for rect in area[5]:
            if area[3]:
                picture.rect(rect, "#ffffff")
                picture.rect(rect, hex_colour(COLOURS[area[3]]), 'fill-opacity="0.16"')
            else:
                picture.rect(rect, "#ffffff")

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
    gallery = None
    for box in boxes:
        if box.group != "Landmarks":
            continue
        colour = hex_colour([round(c * 255) for c in box.props["Color"]])
        if box.name == "Gallery":
            gallery = (box, colour)
        elif box.name.startswith("Stair_"):
            picture.rect(footprint(box), colour, 'stroke="#333333"')
        elif box.name in layout["landmarks"]:
            picture.rect(footprint(box), colour, 'stroke="#000000" stroke-width="2"')
        elif box.name.startswith("Restroom_"):
            x0, x1, z0, z1 = footprint(box)
            if x1 - x0 > z1 - z0:
                z0, z1 = z0 - 0.5, z1 + 0.5
            picture.rect((x0, x1, z0, z1), colour)
    if gallery:
        picture.rect(footprint(gallery[0]), gallery[1], 'stroke="#000000"')
    for box in boxes:
        if box.name == "Gallery_EdgeTop":
            picture.rect(footprint(box), hex_colour(EDGE_COLOUR))

    for box in boxes:
        if box.name.startswith("Band_"):
            colour = hex_colour([round(c * 255) for c in box.props["Color"]])
            x0, x1, z0, z1 = footprint(box)
            # Drawn wider than the part, on the side of its area, so that it can be seen.
            rects = AREAS[box.name.split("_")[1]][5]
            if x1 - x0 > z1 - z0:
                plane = (z0 + z1) / 2
                into = 1 if in_rects(rects, (x0 + x1) / 2, plane + 0.5) else -1
                z0, z1 = sorted((plane, plane + into))
            else:
                plane = (x0 + x1) / 2
                into = 1 if in_rects(rects, plane + 0.5, (z0 + z1) / 2) else -1
                x0, x1 = sorted((plane, plane + into))
            picture.rect((x0, x1, z0, z1), colour)

    gaps = {}
    for box in boxes:
        if box.name.startswith("GapStrip_"):
            gaps.setdefault(box.name.split("_")[1], []).append(box)
    drawn = {}
    for name, strips in sorted(gaps.items()):
        first, second = strips[0], strips[-1]
        if first.size[0] > first.size[2]:  # The wall runs along X.
            rect = (first.low[0], first.high[0], first.centre[2], second.centre[2])
        else:
            rect = (first.centre[0], second.centre[0], first.low[2], first.high[2])
        picture.rect(rect, hex_colour(STRIP_COLOUR), 'stroke="#000000" stroke-dasharray="4 2"')
        drawn[name] = rect

    for loop in HALL_LOOPS:
        points = " ".join("%g,%g" % (number(sx(x)), number(sz(z))) for x, z in loop)
        picture.raw(
            '<polygon points="%s" fill="none" stroke="#cc0077" stroke-width="2.5" '
            'stroke-dasharray="10 7" opacity="0.7"/>' % points
        )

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

    # Ways out: an arrow through each doorway, and its number inside each area it serves.
    doorways = find_doorways([b for b in boxes if b.collides], layout)
    exits = {}
    for rect, axis, _ in passages(layout, doorways):
        x, z = (rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2
        half = (rect[3] - rect[2]) / 2 if axis == "x" else (rect[1] - rect[0]) / 2
        dx, dz = (0, half + 2.5) if axis == "x" else (half + 2.5, 0)
        picture.arrow(sx(x - dx), sz(z - dz), sx(x + dx), sz(z + dz))
        for name in rect_areas(rect):
            px, pz = (x, rect[3] + 0.5) if axis == "x" else (rect[1] + 0.5, z)
            way = 1 if in_rects(AREAS[name][5], px, pz) else -1
            reach = half + 3
            at = (x, z + way * reach) if axis == "x" else (x + way * reach, z)
            exits.setdefault(name, []).append((at[1], at[0]))
    for found in exits.values():
        for index, (z, x) in enumerate(sorted(found), 1):
            picture.disc(sx(x), sz(z), str(index), "#222222", 9, 13)

    for name, area in AREAS.items():
        x, z = area[4]
        size = 20 if area[2] == "room" else 18
        picture.text(sx(x), sz(z), area[0], size, bold=True)
        if area[3] and area[2] == "hall":
            picture.text(sx(x), sz(z) + 19, "%s bands" % area[3], 14)
    for _, label, (x, z), _ in layout["landmarks"].values():
        picture.text(sx(x), sz(z), label, 14)
    for name, (x0, x1, z0, z1) in drawn.items():
        x, z = (x0 + x1) / 2, (z0 + z1) / 2
        if x1 - x0 > z1 - z0:
            picture.juke(sx(x), sz(z + GAP_LABEL_OFFSET), "S")
            picture.text(sx(x0 - 1), sz(z + GAP_LABEL_OFFSET), name, 16, "end", True)
        else:
            picture.juke(sx(x + GAP_LABEL_OFFSET), sz(z), "S")
            picture.text(sx(x - 2), sz(z), name, 16, "end", True)

    for room, index in TABLE_LOOPS:
        x0, x1, z0, z1 = layout["tables"][room][index - 1]
        picture.juke(sx((x0 + x1) / 2), sz((z0 + z1) / 2), "T")
    for loop in HALL_LOOPS:
        picture.juke(sx(loop[0][0] + 8), sz(loop[0][1]), "H")
    for room in TWO_DOOR_ROOMS:
        x, z = AREAS[room][4]
        picture.juke(sx(x), sz(z) - 24, "R")

    for zone, (x, z) in ZONE_LABELS.items():
        picture.text(sx(x), sz(z), "students %d" % zone, 16, bold=True, colour="#1a4fd0")
    for zone, (x, z) in CHASER_LABELS.items():
        picture.text(sx(x), sz(z), "chaser %d" % zone, 16, bold=True, colour="#c00000")
    for label, x, z in NOTE_LABELS:
        picture.text(sx(x), sz(z), label, 16, bold=True)

    # North arrow and scale bar.
    nx, ny = sx(130), sz(-55)
    picture.raw(
        '<path d="M%g %g l14 34 -14 -10 -14 10 z" fill="#000000"/>' % (number(nx), number(ny - 26))
    )
    picture.text(nx, ny + 28, "North", 18, bold=True)
    bar_x, bar_y = sx(-60), sz(244)
    for i in range(5):
        picture.raw(
            '<rect x="%g" y="%g" width="%g" height="9" fill="%s" stroke="#000000"/>'
            % (
                number(bar_x + i * 20 * SCALE),
                number(bar_y),
                20 * SCALE,
                "#000000" if i % 2 == 0 else "#ffffff",
            )
        )
    for i in (0, 20, 40, 60, 80, 100):
        picture.text(bar_x + i * SCALE, bar_y + 24, str(i), 14)
    picture.text(bar_x + 50 * SCALE, bar_y - 14, "scale in studs", 16)

    legend(picture)

    width, height = LEGEND_X + LEGEND_WIDTH, TOP + PLAN_HEIGHT + 20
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
        picture.text(x, y, value, 20, "start", True)
        y += 34

    def row(symbol, value, more=None):
        nonlocal y
        symbol(x + 16, y)
        picture.text(x + 40, y, value, 16, "start")
        if more:
            y += 20
            picture.text(x + 40, y, more, 16, "start")
        y += 30

    def swatch(fill, extra='stroke="#000000"'):
        def paint(cx, cy):
            picture.raw(
                '<rect x="%g" y="%g" width="28" height="16" fill="%s" %s/>'
                % (number(cx - 14), number(cy - 8), fill, extra)
            )

        return paint

    def arrow(cx, cy):
        picture.arrow(cx - 14, cy, cx + 14, cy)

    def exit_number(cx, cy):
        picture.disc(cx, cy, "1", "#222222", 9, 13)

    def juke(value):
        return lambda cx, cy: picture.juke(cx, cy, value)

    heading("Key")
    row(swatch("#444444"), "Wall")
    row(arrow, "Doorway, 10 wide")
    row(exit_number, "Way out number, inside its area")
    row(swatch("#8fd3ff", 'stroke="#005a8c"'), "Window: see through, not walk")
    row(
        swatch(hex_colour(STRIP_COLOUR), 'stroke="#000000" stroke-dasharray="4 2"'),
        "Low gaps G1 to G9: need sliding,",
        "which is not built yet",
    )
    row(swatch("#b08d63"), "Table")
    row(swatch("#878c91"), "Lockers (in halls: hall colour)")
    row(picture.locker_marker, "Locker task point")
    row(picture.task, "Task spot")
    row(swatch("#1a4fd0"), "Student spawn pad, zones 1 to 4")
    row(picture.chaser, "Chaser spawn (faces south)")
    row(swatch(hex_colour(STAIR_COLOUR)), "Gym stairs, rising south")
    row(swatch(hex_colour(GALLERY_COLOUR)), "Gallery, upstairs")
    row(swatch(hex_colour(RESTROOM_COLOUR)), "Restroom doors (stay closed)")
    y += 16
    heading("Juke spots")
    row(juke("T"), "Table loop")
    row(juke("H"), "Hallway loop (dashed line)")
    row(juke("S"), "Slide through a low gap")
    row(juke("R"), "Two-doorway room")
    y += 16
    heading("Wall bands")
    for colour in COLOURS:
        names = [a[0] for a in AREAS.values() if a[3] == colour]
        row(swatch(hex_colour(COLOURS[colour])), "%s: %s" % (colour, names[0]))
        for more in names[1:]:
            y -= 10
            picture.text(x + 40, y, more, 16, "start")
            y += 30


# ---------------------------------------------------------------------------


def school_map(boxes, config, layout):
    """What the minimap draws, as a Luau module. Floors are drawn on a dark backing, so walls are the
    gaps between them, and this takes far fewer frames than drawing the walls."""
    halls = [rect for area in AREAS.values() if area[2] == "hall" for rect in area[5]]
    rooms = [rect for area in AREAS.values() if area[2] == "room" for rect in area[5]]
    colliding = [box for box in boxes if box.collides]
    doors = [way[0] for way in passages(layout, find_doorways(colliding, layout))]
    solids = list(layout["full"].values())
    # The school's extent, with its outer walls.
    edges = halls + rooms + view_blockers(boxes, config, False)
    lines = [
        "-- Generated by tools/map/build_map.py. Do not edit: change the layout there and run it again.",
        "-- The school seen from above, in studs, for the minimap. X is east and Z is south. Each",
        "-- rectangle is { x0, x1, z0, z1 }.",
        "return table.freeze({",
        "\t-- The north-west and south-east corners.",
        "\tlow = Vector2.new(%s, %s)," % (number(min(r[0] for r in edges)), number(min(r[2] for r in edges))),
        "\thigh = Vector2.new(%s, %s)," % (number(max(r[1] for r in edges)), number(max(r[3] for r in edges))),
    ]
    for name, rects in (("halls", halls), ("rooms", rooms), ("doors", doors), ("solids", solids)):
        lines.append("\t%s = {" % name)
        lines += ["\t\t{ %s }," % ", ".join(str(number(v)) for v in rect) for rect in rects]
        lines.append("\t},")
    lines.append("})")
    return "\n".join(lines) + "\n"


def generate(layout=None, config=None):
    """Returns ({path: text}, failures, measurements)."""
    layout = layout or default_layout()
    config = config or read_config()
    models = build_models(layout, config)
    boxes = parse_models(models)
    failures, measures = check_parts(boxes, layout, config)
    svg, collisions = draw(boxes, layout, config)
    outputs = {MAP_DIR / (name + ".model.json"): text for name, text in models.items()}
    outputs[SVG_PATH] = svg
    outputs[SCHOOL_MAP_PATH] = school_map(boxes, config, layout)
    # Apart from the school: its parts are not in its checks, its walking or its picture.
    lobby = model_text(build_lobby())
    outputs[MAP_DIR / "Lobby.model.json"] = lobby
    boxes = [Box("Lobby", entry) for entry in json.loads(lobby)["children"]]
    failures += check_lobby(boxes, config)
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
