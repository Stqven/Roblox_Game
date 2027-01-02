#!/usr/bin/env python3
"""Generates the movement test gym, and checks the generated parts.

Usage: python3 tools/map/build_gym.py          check, then write tests/gym/map/
       python3 tools/map/build_gym.py --check  check, and fail if the committed file is stale

Coordinates are studs: X east, Z south (north is -Z). Boxes are (x0, x1, y0, y1, z0, z1). The floor
is y = 0. Edit the layout below and run this again; never edit the output by hand.
"""

import json
import math
import sys

# Importing the school generator must not leave a __pycache__ in the repo.
sys.dont_write_bytecode = True

from build_map import EPS, ROOT, Box, number, overlap, part, read_config, slope_steepest  # noqa: E402

# Its own folder: map/ is published, and the school generator rejects files it did not write.
GYM_DIR = ROOT / "tests" / "gym" / "map"
MODEL_PATH = GYM_DIR / "TestGym.model.json"
PROJECT_PATH = ROOT / "gym.project.json"

# Every name starts with this, so that the gym can be counted in a built place. A plain "Gym" would
# clash with the school's gymnasium.
PREFIX = "TestGym_"

# ---------------------------------------------------------------------------
# Layout: everything about the gym is here, down to the "Parts" heading.

GREY = (150, 150, 155)
PAINT = (60, 60, 65)
WHITE = (240, 240, 240)
YELLOW = (240, 228, 66)

SPAWN = (-2, 2, 0, 1, 12, 16)

# The strip that stays clear for the walk test: the sprint lane and its run-off.
LANE = (-6, 6, -165, 20)  # (x0, x1, z0, z1)
MARKS = range(0, 101, 10)  # studs north of z = 0
SLIDE_PAINT = (14, 24, 0, 0.05, -40, 0)

WALLS = {
    "LowGapBar": (14, 24, 3.5, 10, -21, -19),
    "Corner_West": (33, 34, 0, 10, -31, 0),
    "Corner_North": (34, 64, 0, 10, -31, -30),
    "Corner_InnerVertical": (46, 47, 0, 10, -17, 0),
    "Corner_InnerHorizontal": (46, 64, 0, 10, -18, -17),
    "UTurn_West": (33, 34, 0, 10, -91, -50),
    "UTurn_East": (59, 60, 0, 10, -91, -50),
    "UTurn_North": (34, 59, 0, 10, -91, -90),
    "UTurn_Divider": (46, 47, 0, 10, -78, -50),
    "Hallway_West": (13, 14, 0, 14, -150, -110),
    "Hallway_Middle": (30, 31, 0, 14, -150, -110),
    "Hallway_East": (51, 52, 0, 14, -150, -110),
    "PairWall_West": (-33, -32, 0, 24, -75, -45),
    "PairWall_East": (-20, -19, 0, 24, -75, -45),
    # A wall with a doorway: a run has to end at the frame.
    "FrameWall_South": (-81, -80, 0, 12, -50, -20),
    "FrameWall_PostSouth": (-81.15, -79.85, 0, 12, -53, -50),
    "FrameWall_PostNorth": (-81.15, -79.85, 0, 12, -62, -59),
    "FrameWall_North": (-81, -80, 0, 12, -92, -62),
}
PAIR_WALLS = ("PairWall_West", "PairWall_East")
RUNNABLE = (
    *PAIR_WALLS,
    "FrameWall_South",
    "FrameWall_North",
    # A hallway 16 wide and one 20 wide, to try a wall jump across.
    "Hallway_West",
    "Hallway_Middle",
    "Hallway_East",
)

TABLES = [
    (-22, -18, 0, 3, -10, -2),
    (-36, -32, 0, 3, -10, -2),
    (-22, -18, 0, 3, -28, -20),
    (-36, -32, 0, 3, -28, -20),
]

# Side by side from south to north, so each is one jump above the last. The east face is the drop.
LEDGE_HEIGHTS = (4, 8, 12, 16, 18)
LEDGE_X = (-62, -54)
LEDGE_DEPTH = 10

# The ramp and the stairs share a top edge, so you walk up one and down the other.
RAMP = (-34, -26, 0, 8, -116, -100)
# A wedge is high at its own +Z, and this one must be high at the north end, so it is turned round.
RAMP_ROTATION = (-1, 0, 0, 0, 1, 0, 0, 0, -1)
STEPS = 8
STEP_RISE = 1
STEP_TREAD = 1.4

LABEL_BOTTOM = 5.8  # above head height
LINE_HEIGHT = 1.2
LABEL_WIDTH = 8
MARK_LABEL_WIDTH = 3
MARK_LABEL_X = 8

# name: (x, z, lines)
LABELS = {
    "Sprint": (-12, 4, ["Sprint lane", "100 long", "12 wide"]),
    "RunOff": (-12, -104, ["Run-off", "65 long"]),
    "Slide": (19, 5, ["Slide lane", "40 long", "10 wide"]),
    "LowGap": (19, -14.5, ["Low gap", "3.5 high"]),
    "Corner": (40, 6, ["90 corner", "12 wide", "legs 30"]),
    "UTurn": (46.5, -45, ["U-turn", "12 wide", "40 long"]),
    "Hallway16": (22, -105, ["Hallway", "16 wide", "40 long", "wallrun ok"]),
    "Hallway20": (41, -105, ["Hallway", "20 wide", "40 long", "wallrun ok"]),
    "Table_1": (-20, -6, ["Table", "4 x 8", "3 high"]),
    "Table_2": (-34, -6, ["Table", "4 x 8", "3 high"]),
    "Table_3": (-20, -24, ["Table", "4 x 8", "3 high"]),
    "Table_4": (-34, -24, ["Table", "4 x 8", "3 high"]),
    "PairWall": (-26, -40, ["Wall pair", "12 apart", "30 long", "24 high", "wallrun ok"]),
    "FrameWall": (-73, -16, ["Door frame", "6 wide", "12 high", "wallrun ok", "not frame"]),
    "Ledge_4": (-49.5, -5, ["Ledge 4", "10 x 8"]),
    "Ledge_8": (-49.5, -15, ["Ledge 8", "10 x 8"]),
    "Ledge_12": (-49.5, -25, ["Ledge 12", "10 x 8"]),
    "Ledge_16": (-49.5, -35, ["Ledge 16", "10 x 8"]),
    "Ledge_18": (-49.5, -45, ["Ledge 18", "10 x 8"]),
    "Ramp": (-30, -95, ["Ramp", "8 wide", "16 long", "8 high"]),
    "Stairs": (-30, -133, ["Stairs", "8 wide", "8 high", "8 steps"]),
}


def default_layout():
    """The layout as one dictionary, so that checks can be tried against a broken copy."""
    solids = dict(WALLS)
    for index, box in enumerate(TABLES, 1):
        solids["Table_%d" % index] = box
    for index, height in enumerate(LEDGE_HEIGHTS):
        south = -LEDGE_DEPTH * index
        solids["Ledge_%d" % height] = (*LEDGE_X, 0, height, south - LEDGE_DEPTH, south)
    # Only seen. As in the school, a body meets the slope and the landing below instead.
    steps = {}
    x0, x1, _, top, north, _ = RAMP
    for index in range(STEPS):
        south = north - STEP_TREAD * index
        steps["Stair_%d" % (index + 1)] = (
            x0,
            x1,
            0,
            top - STEP_RISE * index,
            south - STEP_TREAD,
            south,
        )
    # Level over the top step, then down along the front edges of the others to the floor.
    solids["StairLanding"] = (x0, x1, 0, top, north - STEP_TREAD, north)
    slope = (x0, x1, 0, top, north - STEP_TREAD * (STEPS + 1), north - STEP_TREAD)

    paint = {
        "LanePaint": ((LANE[0], LANE[1], 0, 0.05, LANE[2], LANE[3]), PAINT),
        "SlidePaint": (SLIDE_PAINT, PAINT),
    }
    labels = {name: (x, z, list(lines), LABEL_WIDTH) for name, (x, z, lines) in LABELS.items()}
    for mark in MARKS:
        box = (LANE[0], LANE[1], 0.05, 0.1, -mark - 0.25, -mark + 0.25)
        paint["LaneMark_%d" % mark] = (box, WHITE)
        labels["Mark_%d" % mark] = (MARK_LABEL_X, -mark, [str(mark)], MARK_LABEL_WIDTH)
    for height in LEDGE_HEIGHTS:
        box = solids["Ledge_%d" % height]
        edge = (LEDGE_X[1] - 0.3, LEDGE_X[1] + 0.05, height - 0.3, height + 0.05, box[4], box[5])
        paint["LedgeEdge_%d" % height] = (edge, YELLOW)

    return {
        "spawn": SPAWN,
        "solids": solids,
        "steps": steps,
        "slope": slope,
        "tags": {name: ["WallRunnable"] for name in RUNNABLE},
        "ramp": RAMP,
        "ramp_rotation": RAMP_ROTATION,
        "paint": paint,
        "labels": labels,
    }


# ---------------------------------------------------------------------------
# Parts


def label_part(name, x, z, lines, width):
    """An invisible block that holds a sign which always turns to face the player."""
    height = number(LINE_HEIGHT * len(lines))
    y = LABEL_BOTTOM + height / 2
    box = (x - 0.1, x + 0.1, y - 0.1, y + 0.1, z - 0.1, z + 0.1)
    entry = part(PREFIX + "Label_" + name, box, solid=False, Transparency=1, CastShadow=False)
    text = {
        "Size": {"UDim2": [[1, 0], [1, 0]]},
        "BackgroundColor3": [0.08, 0.08, 0.08],
        "BackgroundTransparency": 0.25,
        "BorderSizePixel": 0,
        "Font": "SourceSansBold",
        "Text": "\n".join(lines),
        "TextColor3": [1, 1, 1],
        "TextScaled": True,
    }
    entry["children"] = [
        {
            "name": "Sign",
            "className": "BillboardGui",
            # Scale on a BillboardGui is studs.
            "properties": {
                "Size": {"UDim2": [[width, 0], [height, 0]]},
                "AlwaysOnTop": False,
                "LightInfluence": 0,
                "MaxDistance": 60,
            },
            "children": [{"name": "Label", "className": "TextLabel", "properties": text}],
        }
    ]
    return entry


def build_model(layout):
    """The text of the .model.json, one part per line."""
    spawn = part(
        PREFIX + "Spawn",
        layout["spawn"],
        class_name="SpawnLocation",
        solid=False,
        Transparency=1,
        CastShadow=False,
        Neutral=True,
        Duration=0,
    )
    parts = [spawn]
    for name, (box, colour) in layout["paint"].items():
        parts.append(part(PREFIX + name, box, colour, solid=False, CastShadow=False))
    for name, box in layout["solids"].items():
        tags = layout["tags"].get(name)
        parts.append(part(PREFIX + name, box, GREY, **({"Tags": tags} if tags else {})))
        if name == "StairLanding":
            parts[-1]["properties"].update(Transparency=1, CastShadow=False)
    ramp = part(PREFIX + "Ramp", layout["ramp"], GREY, class_name="WedgePart")
    ramp["properties"]["CFrame"][3:] = list(layout["ramp_rotation"])
    parts.append(ramp)
    for name, box in layout["steps"].items():
        # Rays still stop at them, as in the school.
        parts.append(part(PREFIX + name, box, GREY))
        parts[-1]["properties"].update(CanCollide=False, CanTouch=False)
    # High at its own +Z, which is the south end here.
    slope = part(PREFIX + "StairSlope", layout["slope"], class_name="WedgePart", Transparency=1, CastShadow=False)
    parts.append(slope)
    for name, (x, z, lines, width) in layout["labels"].items():
        parts.append(label_part(name, x, z, lines, width))
    lines = ",\n".join("    " + json.dumps(entry) for entry in parts)
    return '{\n  "className": "Folder",\n  "children": [\n%s\n  ]\n}\n' % lines


# ---------------------------------------------------------------------------
# Checks. These read the generated JSON back, so they test the parts that Rojo will build.

# The sizes that were asked for, written out apart from the layout so that a slip there is caught.
ASKED = {
    "sprint lane length": [100],
    "slide lane length": [40],
    "narrow hallway width": [16],
    "wide hallway width": [20],
    "wall pair gap": [12],
    "wall pair length": [30, 30],
    "wall pair height": [24, 24],
    "doorway width": [6],
    "door wall height": [12, 12, 12, 12],
    "door wall length": [30, 30],
    "ledge heights": [4, 8, 12, 16, 18],
    "table heights": [3, 3, 3, 3],
}

# Pieces that must meet face to face, with no gap between them.
CONTACTS = [
    ("FrameWall_South", "FrameWall_PostSouth"),
    ("FrameWall_PostNorth", "FrameWall_North"),
    ("Corner_West", "Corner_North"),
    ("Corner_InnerVertical", "Corner_InnerHorizontal"),
    ("UTurn_West", "UTurn_North"),
    ("UTurn_East", "UTurn_North"),
    ("Ledge_4", "Ledge_8"),
    ("Ledge_8", "Ledge_12"),
    ("Ledge_12", "Ledge_16"),
    ("Ledge_16", "Ledge_18"),
    ("Ramp", "Stair_1"),
    ("Ramp", "StairLanding"),
    ("StairLanding", "StairSlope"),
    *[("Stair_%d" % n, "Stair_%d" % (n + 1)) for n in range(1, STEPS)],
]


# Solid pieces whose label in measured() has another name. Written out apart from the layout, so
# that a new piece with no label is noticed.
SHARE_A_LABEL = """
    LowGapBar Corner_West Corner_North Corner_InnerVertical Corner_InnerHorizontal
    UTurn_West UTurn_East UTurn_North UTurn_Divider Hallway_West Hallway_Middle Hallway_East
    PairWall_West PairWall_East
    FrameWall_South FrameWall_PostSouth FrameWall_PostNorth FrameWall_North
    StairLanding StairSlope
""".split()


def shown(*values):
    """One number as a label writes it. Values that should agree but don't are all written."""
    return "/".join(str(v) for v in sorted({number(v) for v in values}))


def measured(boxes):
    """What each label should say, worked out from the parts themselves."""
    b = boxes
    mark_0, mark_100 = b["LaneMark_0"].centre[2], b["LaneMark_100"].centre[2]
    west, north = b["Corner_West"], b["Corner_North"]
    u_west, u_north, divider = b["UTurn_West"], b["UTurn_North"], b["UTurn_Divider"]
    pair_west, pair_east = b["PairWall_West"], b["PairWall_East"]
    stairs = [box for name, box in b.items() if name.startswith("Stair_")]

    want = {
        "Sprint": [
            "Sprint lane",
            "%s long" % shown(mark_0 - mark_100),
            "%s wide" % shown(b["LanePaint"].size[0]),
        ],
        "RunOff": ["Run-off", "%s long" % shown(mark_100 - b["LanePaint"].low[2])],
        "Slide": [
            "Slide lane",
            "%s long" % shown(b["SlidePaint"].size[2]),
            "%s wide" % shown(b["SlidePaint"].size[0]),
        ],
        "LowGap": ["Low gap", "%s high" % shown(b["LowGapBar"].low[1])],
        "Corner": [
            "90 corner",
            "%s wide"
            % shown(
                b["Corner_InnerVertical"].low[0] - west.high[0],
                b["Corner_InnerHorizontal"].low[2] - north.high[2],
            ),
            "legs %s" % shown(west.high[2] - north.high[2], north.high[0] - west.high[0]),
        ],
        "UTurn": [
            "U-turn",
            "%s wide"
            % shown(divider.low[0] - u_west.high[0], b["UTurn_East"].low[0] - divider.high[0]),
            "%s long" % shown(u_west.high[2] - u_north.high[2]),
        ],
        "PairWall": [
            "Wall pair",
            "%s apart" % shown(pair_east.low[0] - pair_west.high[0]),
            "%s long" % shown(pair_west.size[2], pair_east.size[2]),
            "%s high" % shown(pair_west.high[1], pair_east.high[1]),
            "wallrun ok",
        ],
        "FrameWall": [
            "Door frame",
            "%s wide" % shown(b["FrameWall_PostSouth"].low[2] - b["FrameWall_PostNorth"].high[2]),
            "%s high" % shown(*[box.high[1] for n, box in b.items() if n.startswith("FrameWall_")]),
            "wallrun ok",
            "not frame",
        ],
        "Ramp": [
            "Ramp",
            "%s wide" % shown(b["Ramp"].size[0]),
            "%s long" % shown(b["Ramp"].size[2]),
            "%s high" % shown(b["Ramp"].high[1]),
        ],
        "Stairs": [
            "Stairs",
            "%s wide" % shown(*[step.size[0] for step in stairs]),
            "%s high" % shown(max(step.high[1] for step in stairs)),
            "%d steps" % len(stairs),
        ],
    }
    for name, left, right in (("Hallway16", "West", "Middle"), ("Hallway20", "Middle", "East")):
        a, c = b["Hallway_" + left], b["Hallway_" + right]
        want[name] = [
            "Hallway",
            "%s wide" % shown(c.low[0] - a.high[0]),
            "%s long" % shown(a.size[2], c.size[2]),
            "wallrun ok",
        ]
    for n in range(1, len(TABLES) + 1):
        table = b["Table_%d" % n]
        want["Table_%d" % n] = [
            "Table",
            "%s x %s" % (shown(table.size[0]), shown(table.size[2])),
            "%s high" % shown(table.high[1]),
        ]
    for height in LEDGE_HEIGHTS:
        ledge = b["Ledge_%d" % height]
        want["Ledge_%d" % height] = [
            "Ledge %s" % shown(ledge.high[1]),
            "%s x %s" % (shown(ledge.size[2]), shown(ledge.size[0])),
        ]
    for mark in MARKS:
        want["Mark_%d" % mark] = [shown(-b["LaneMark_%d" % mark].centre[2])]
    return want


def asked_sizes(b):
    return {
        "sprint lane length": [b["LaneMark_0"].centre[2] - b["LaneMark_100"].centre[2]],
        "slide lane length": [b["SlidePaint"].size[2]],
        "narrow hallway width": [b["Hallway_Middle"].low[0] - b["Hallway_West"].high[0]],
        "wide hallway width": [b["Hallway_East"].low[0] - b["Hallway_Middle"].high[0]],
        "wall pair gap": [b["PairWall_East"].low[0] - b["PairWall_West"].high[0]],
        "wall pair length": [b[name].size[2] for name in PAIR_WALLS],
        "wall pair height": [b[name].size[1] for name in PAIR_WALLS],
        "doorway width": [b["FrameWall_PostSouth"].low[2] - b["FrameWall_PostNorth"].high[2]],
        "door wall height": [v.size[1] for n, v in b.items() if n.startswith("FrameWall_")],
        "door wall length": [b["FrameWall_South"].size[2], b["FrameWall_North"].size[2]],
        "ledge heights": sorted(v.high[1] for n, v in b.items() if n.startswith("Ledge_")),
        "table heights": [v.size[1] for n, v in b.items() if n.startswith("Table_")],
    }


def meet(a, b):
    """Whether two boxes share part of a face."""
    depths = sorted(overlap(a, b, axis) for axis in range(3))
    return abs(depths[0]) <= EPS and depths[1] > EPS


def column_hits(x, z, radius, y0, y1, box):
    """Whether an upright cylinder reaches into a box."""
    if min(y1, box.high[1]) - max(y0, box.low[1]) <= EPS:
        return False
    nearest_x = min(max(x, box.low[0]), box.high[0])
    nearest_z = min(max(z, box.low[2]), box.high[2])
    return math.hypot(x - nearest_x, z - nearest_z) < radius - EPS


def check_parts(model, floor, config):
    """Returns the failures in the generated model. floor is the baseplate from the project."""
    failures = []
    fail = failures.append
    parts = [Box("TestGym", entry) for entry in json.loads(model)["children"]]
    boxes = {p.name[len(PREFIX) :]: p for p in parts if p.name.startswith(PREFIX)}
    if len(boxes) != len(parts):
        fail("every part needs its own name starting with %s" % PREFIX)
    labels = {n[len("Label_") :]: p for n, p in boxes.items() if n.startswith("Label_")}
    solids = {n: p for n, p in boxes.items() if p.collides}

    for name, values in asked_sizes(boxes).items():
        if [number(v) for v in values] != ASKED[name]:
            fail("%s is %s, not %s" % (name, [number(v) for v in values], ASKED[name]))

    gap = boxes["LowGapBar"].low[1]
    if abs(gap - config["gap_height"]) > EPS:
        fail("the low gap is %s high, not Slide.GapHeight (%s)" % (gap, config["gap_height"]))

    runnable = sorted(n for n, p in boxes.items() if "WallRunnable" in p.tags)
    if runnable != sorted(RUNNABLE):
        fail("WallRunnable is on %s, not only %s" % (runnable, sorted(RUNNABLE)))

    names = sorted(solids)
    for index, a in enumerate(names):
        for b in names[index + 1 :]:
            if all(overlap(solids[a], solids[b], axis) > EPS for axis in range(3)):
                fail("%s overlaps %s" % (a, b))

    # Everything solid stands on the floor, except the bar you slide under.
    for name, box in solids.items():
        if name != "LowGapBar" and abs(box.low[1]) > EPS:
            fail("%s does not stand on the floor" % name)
    if abs(floor.high[1]) > EPS:
        fail("the top of the baseplate is at y = %s, not 0" % number(floor.high[1]))
    for name, box in boxes.items():
        if any(box.low[n] < floor.low[n] or box.high[n] > floor.high[n] for n in (0, 2)):
            fail("%s reaches past the baseplate" % name)

    for a, b in CONTACTS:
        if not meet(boxes[a], boxes[b]):
            fail("%s does not meet %s" % (a, b))

    ramp, stair = boxes["Ramp"], boxes["Stair_1"]
    x, top = ramp.centre[0], ramp.high[1] - 1
    if ramp.class_name != "WedgePart" or not (
        ramp.contains(x, top, ramp.low[2] + 0.5) and not ramp.contains(x, top, ramp.high[2] - 0.5)
    ):
        fail("the ramp does not rise towards the north")
    if abs(ramp.high[1] - stair.high[1]) > EPS:
        fail("the ramp and the stairs do not share a top edge")

    # The slope touches the front edge of every step. The landing covers the first, which is the top one.
    slope, landing = boxes["StairSlope"], boxes["StairLanding"]
    if slope.class_name != "WedgePart" or slope.transparency != 1 or landing.transparency != 1:
        fail("the slope on the stairs is not an invisible wedge with an invisible landing")
    if abs(landing.high[1] - stair.high[1]) > EPS or abs(slope.high[1] - stair.high[1]) > EPS:
        fail("the slope and the landing are not as high as the top step")
    if math.degrees(math.atan2(slope.size[1], slope.size[2])) > slope_steepest(config):
        fail("the slope on the stairs is steeper than %.1f degrees" % slope_steepest(config))
    for n in range(1, STEPS + 1):
        step, near = boxes["Stair_%d" % n], 0.02
        if step.collides or step.props.get("CanQuery") is False:
            fail("%s must not collide, and must be met by rays" % step.name)
        edge, y = step.low[2], step.high[1]
        if slope.contains(x, y + near, edge) or not slope.contains(x, y - 2 * near, edge - near / 2):
            fail("the slope does not touch the edge of %s" % step.name)

    for name, box in solids.items():
        if (
            min(box.high[0], LANE[1]) - max(box.low[0], LANE[0]) > EPS
            and min(box.high[2], LANE[3]) - max(box.low[2], LANE[2]) > EPS
        ):
            fail("%s stands in the walk test lane" % name)

    want = measured(boxes)
    for name in solids:
        if not (name in want or name in SHARE_A_LABEL):
            fail("%s is solid, but no label covers it" % name)
    for name in sorted(set(want) | set(labels)):
        if name not in labels:
            fail("%s has no label" % name)
            continue
        if name not in want:
            fail("the label %s has no piece to check it against" % name)
            continue
        label = labels[name]
        text = (label.text()[0] or "").split("\n")
        if text != want[name]:
            fail("the label %s says %s, but the parts measure %s" % (name, text, want[name]))
        if any(len(line) > 12 for line in text):
            fail("the label %s has a line longer than 12 characters" % name)
        height = label.children[0]["properties"]["Size"]["UDim2"][1][0]
        x, y, z = label.centre
        if abs(height - LINE_HEIGHT * len(text)) > EPS or y - height / 2 < LABEL_BOTTOM - EPS:
            fail("the label %s is the wrong height for its text, or hangs too low" % name)
        for other, box in solids.items():
            if column_hits(x, z, 4, y - height / 2, y + height / 2, box):
                fail("the label %s is too close to %s" % (name, other))
    return failures


def read_floor():
    project = json.loads(PROJECT_PATH.read_text(encoding="utf-8"))
    baseplate = project["tree"]["Workspace"]["Baseplate"]
    entry = {"name": "Baseplate", "className": "Part", "properties": baseplate["$properties"]}
    return Box("Project", entry)


def stale(outputs):
    """Failures for a committed gym that differs from what this script generates."""
    return [
        "%s is stale: run python3 tools/map/build_gym.py" % path.relative_to(ROOT)
        for path, text in outputs.items()
        if not path.is_file() or path.read_bytes() != text.encode("utf-8")
    ]


def generate(layout=None, config=None):
    """Returns ({path: text}, failures)."""
    layout = layout or default_layout()
    config = config or read_config()
    model = build_model(layout)
    return {MODEL_PATH: model}, check_parts(model, read_floor(), config)


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    checking = bool(arguments)
    outputs, failures = generate()

    # Anything else in the folder would be built into the gym without being checked.
    if GYM_DIR.is_dir():
        for path in sorted(GYM_DIR.iterdir()):
            if path not in outputs:
                failures.append("%s was not generated by this script" % path.relative_to(ROOT))

    if checking:
        failures += stale(outputs)

    if failures:
        for failure in failures:
            print("FAIL: %s" % failure, file=sys.stderr)
        return 1
    if not checking:
        for path, text in outputs.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text.encode("utf-8"))
    print("All gym checks passed." if checking else "All gym checks passed. Wrote the gym.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
