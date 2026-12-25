"""What the look board, the textures and the test hallway share: names, colours, sizes, surfaces,
image ids, the heron, and a small PNG writer. Used by the other scripts in this folder.
"""

import json
import math
import struct
import sys
import zlib
from pathlib import Path

# Importing from the map generator must not leave a __pycache__ in the repo.
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[2]
KIT_DIR = ROOT / "kit"
TEXTURE_DIR = KIT_DIR / "textures"
MATERIAL_DIR = KIT_DIR / "materials"
IDS_PATH = KIT_DIR / "image_ids.json"
ASSETS_PATH = ROOT / "docs" / "assets.md"

SCHOOL_NAME = "Tarn Hollow Middle School"
MASCOT = "Herons"

# ---------------------------------------------------------------------------
# Colours. No red, maroon or dark brown wear anywhere.

TEAL = (24, 92, 92)
GOLD = (226, 178, 74)
CREAM = (238, 232, 214)
INK = (28, 34, 36)
WORN_PLATE = (196, 187, 163)

# A stain is pale tea: every channel stays inside this range.
STAIN = (205, 190, 150)
STAIN_DARKEST = (175, 160, 120)

PALE_PLASTER = (184, 182, 172)
RUBBER = (52, 56, 58)
ROOF_BEAM = (150, 154, 152)
LOCKER_WORN = (38, 88, 86)

# Small text: (text, background). Each must have a contrast of at least 4.5 to 1.
TEXT_PAIRS = {
    "clean plate": (INK, CREAM),
    "worn plate": (INK, WORN_PLATE),
    "banner": (CREAM, TEAL),
}

# ---------------------------------------------------------------------------
# Surfaces. "tinted" textures are light greyscale and take the part's colour; the others carry
# their own colour, so their parts are white once the textures are on. TINT_BASE below says how
# light a tinted texture is.

SURFACES = {
    "vct": {
        "name": "VCT",
        "label": "Vinyl tile floor",
        "clean": (168, 160, 144),
        "worn": (150, 143, 128),
        "material": "SmoothPlastic",
        "studs": 8,
        "rough": "rough_tile",
        "tinted": False,
    },
    "wall": {
        "name": "Wall",
        "label": "Wall paint",
        "clean": (214, 210, 194),
        "worn": (200, 195, 176),
        "material": "SmoothPlastic",
        "studs": 8,
        "rough": "rough_semigloss",
        "tinted": True,
    },
    "ceiling": {
        "name": "Ceiling",
        "label": "Ceiling tile",
        "clean": (226, 224, 214),
        "worn": (214, 208, 190),
        "material": "Plaster",
        "studs": 8,
        "rough": "rough_matte",
        "tinted": False,
    },
    "gymwood": {
        "name": "GymWood",
        "label": "Gym wood",
        "clean": (196, 150, 96),
        "worn": (176, 138, 94),
        "material": "WoodPlanks",
        "studs": 8,
        "rough": "rough_semigloss",
        "tinted": False,
    },
    "cafetile": {
        "name": "CafeTile",
        "label": "Cafeteria tile",
        "clean": (222, 224, 216),
        "worn": (204, 203, 188),
        "material": "CeramicTiles",
        "studs": 8,
        "rough": "rough_tile",
        "tinted": False,
    },
    "locker": {
        "name": "Locker",
        "label": "Locker metal",
        "clean": TEAL,
        "worn": LOCKER_WORN,
        "material": "SmoothPlastic",
        "studs": 4,
        "rough": "rough_semigloss",
        "tinted": True,
    },
}
FINISHES = ("clean", "worn")
ROUGHNESS = {"rough_semigloss": 90, "rough_tile": 70, "rough_matte": 220}

COLOUR_IMAGES = ["%s_%s" % (key, finish) for key in SURFACES for finish in FINISHES]
IMAGES = COLOUR_IMAGES + list(ROUGHNESS) + ["decals"]

# The overall grey of each tinted texture. The part's colour is divided by it, so that the surface
# comes out in its own colour. The lockers' is well below white to leave room for pale scratches.
TINT_BASE = {"wall": 244, "locker": 190}


def part_colour(surface, colour):
    """The colour to give a part of a tinted surface once its texture is on."""
    return tuple(min(255, round(c * 255 / TINT_BASE[surface])) for c in colour)


# Quarters of the decal sheet, as (column, row).
DECALS = {"stain": (0, 0), "crack": (1, 0), "scuff": (0, 1), "heron": (1, 1)}


def variant_name(surface, finish):
    return "Kit_%s_%s" % (SURFACES[surface]["name"], finish.capitalize())


def read_ids(path=IDS_PATH):
    """Image name to asset id or None. A person fills the file in after uploading."""
    ids = json.loads(path.read_text(encoding="utf-8"))
    if sorted(ids) != sorted(IMAGES):
        raise SystemExit("%s must name exactly these images: %s" % (path, ", ".join(IMAGES)))
    for name, value in ids.items():
        if value is not None and (type(value) is not int or value <= 0):
            raise SystemExit("%s: %s must be a positive whole number or null" % (path, name))
    return ids


def variant_ids(ids, surface, finish):
    """The (colour, roughness) ids of a variant, or None while either is missing."""
    colour = ids["%s_%s" % (surface, finish)]
    rough = ids[SURFACES[surface]["rough"]]
    return (colour, rough) if colour and rough else None


def contrast(a, b):
    def luminance(colour):
        linear = [
            c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
            for c in (channel / 255 for channel in colour)
        ]
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]

    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


# ---------------------------------------------------------------------------
# The heron: an original flat side-on bird facing left, as polygons in a 100 x 100 box, y down.


def bezier(p0, p1, p2, p3, steps=24):
    points = []
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        points.append(
            tuple(
                u**3 * p0[n] + 3 * u * u * t * p1[n] + 3 * u * t * t * p2[n] + t**3 * p3[n]
                for n in (0, 1)
            )
        )
    return points


def thick(points, widths):
    """A tapering stroke along points, as one polygon. widths is (at the start, at the end)."""
    left, right = [], []
    last = len(points) - 1
    for i, (x, y) in enumerate(points):
        ax, ay = points[max(i - 1, 0)]
        bx, by = points[min(i + 1, last)]
        length = math.hypot(bx - ax, by - ay) or 1
        nx, ny = -(by - ay) / length, (bx - ax) / length
        half = (widths[0] + (widths[1] - widths[0]) * i / last) / 2
        left.append((x + nx * half, y + ny * half))
        right.append((x - nx * half, y - ny * half))
    return left + right[::-1]


def heron():
    body = bezier((40, 50), (50, 36), (74, 42), (94, 68)) + bezier((94, 68), (70, 68), (44, 70), (40, 50))
    neck = thick(bezier((48, 52), (26, 44), (56, 30), (36, 18)), (11, 5))
    head = [(36 + 6.5 * math.cos(a / 12 * math.pi), 18 + 4.5 * math.sin(a / 12 * math.pi)) for a in range(24)]
    beak = [(32, 15), (6, 24), (33, 21)]
    plume = thick(bezier((39, 15), (48, 11), (53, 14), (59, 20)), (3, 0.6))
    near = thick([(62, 64), (58, 80), (62, 96)], (3, 2.4))
    far = thick([(70, 65), (73, 80), (78, 95)], (3, 2.4))
    foot_near = thick([(62, 96), (52, 97)], (2.4, 1.6))
    foot_far = thick([(78, 95), (69, 97)], (2.4, 1.6))
    return [body, neck, head, beak, plume, near, far, foot_near, foot_far]


# ---------------------------------------------------------------------------
# PNG: 8 bits a channel, 1 (grey), 3 (RGB) or 4 (RGBA) channels, no filtering.

PNG_TYPES = {1: 0, 3: 2, 4: 6}


def png_bytes(width, height, channels, pixels):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    row = width * channels
    raw = b"".join(b"\x00" + bytes(pixels[y * row : (y + 1) * row]) for y in range(height))
    header = struct.pack(">IIBBBBB", width, height, 8, PNG_TYPES[channels], 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def png_pixels(data):
    """(width, height, channels, pixels) of a PNG that png_bytes wrote."""
    width, height, _, kind = struct.unpack(">IIBB", data[16:26])
    channels = {kind_: count for count, kind_ in PNG_TYPES.items()}[kind]
    packed, at = b"", 8
    while at < len(data):
        length = struct.unpack(">I", data[at : at + 4])[0]
        if data[at + 4 : at + 8] == b"IDAT":
            packed += data[at + 8 : at + 8 + length]
        at += length + 12
    raw = zlib.decompress(packed)
    row = width * channels + 1
    if any(raw[y * row] for y in range(height)):
        raise ValueError("this PNG uses filtering")
    return width, height, channels, b"".join(raw[y * row + 1 : (y + 1) * row] for y in range(height))
