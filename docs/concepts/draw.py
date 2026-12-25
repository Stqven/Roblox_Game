"""Draws the concept sheet and finisher storyboard: python3 docs/concepts/draw.py"""

from pathlib import Path

OUT = Path(__file__).parent
SKIN, HAIR, SUIT, SHIRT, SHOE = "#e6d3c8", "#f3ecd2", "#15141a", "#2b2932", "#08080b"
OUTLINE = 'stroke="#4a4753" stroke-width="3"'
EYE, STUDENT, STUDENT_SKIN, DARK = "#ffe66b", "#4f7d8c", "#b98a68", "#14141b"


def line(points, colour, width):
    path = " ".join(f"{x},{y}" for x, y in points)
    return (f'<polyline points="{path}" fill="none" stroke="{colour}" stroke-width="{width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')


def ellipse(x, y, rx, ry, colour, extra=""):
    return f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{colour}" {extra}/>'


def rect(x, y, w, h, colour, extra=""):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{colour}" {extra}/>'


def path(d, colour, extra=""):
    return f'<path d="{d}" fill="{colour}" {extra}/>'


def text(x, y, words, size=16, colour="#e8e8ee", anchor="middle"):
    return (f'<text x="{x}" y="{y}" fill="{colour}" font-size="{size}" text-anchor="{anchor}" '
            f'font-family="Helvetica, Arial, sans-serif">{words}</text>')


def group(x, y, scale, parts, extra=""):
    return f'<g transform="translate({x} {y}) scale({scale})" {extra}>{"".join(parts)}</g>'


def face():
    """Front of her head, centred on 0,0 and about 200 tall."""
    return [
        ellipse(0, -92, 44, 34, HAIR), ellipse(0, -30, 88, 78, HAIR),
        ellipse(0, 6, 76, 90, SKIN),
        path("M-80 -4 Q-70 -92 0 -92 Q70 -92 80 -4 Q46 -50 0 -48 Q-46 -50 -80 -4Z", HAIR),
        ellipse(-30, -4, 19, 14, "#5b4a52"), ellipse(30, -4, 19, 14, "#5b4a52"),
        ellipse(-30, -4, 11, 9, EYE), ellipse(30, -4, 11, 9, EYE),
        line([(-50, -28), (-14, -22)], "#cdbf9c", 6), line([(50, -28), (14, -22)], "#cdbf9c", 6),
        path("M0 0 Q-16 32 -9 36 Q0 42 9 36 Q16 32 0 0Z", "#d4bbae"),
        ellipse(10, 27, 5, 5, "#8f6257"),
        path("M-42 58 Q0 78 42 58", "none", 'stroke="#6d3f45" stroke-width="6" stroke-linecap="round"'),
    ]


def front(arms=((-62, 170), (-70, 268)), other=((62, 170), (70, 268)), feet=(0, 0)):
    """Narrow collarbones, very long arms and a black dress to the ankles."""
    parts = [ellipse(-26, 392 + feet[0], 23, 10, SHOE), ellipse(26, 392 + feet[1], 23, 10, SHOE)]
    parts += [path("M-34 58 Q0 46 34 58 Q50 110 60 176 Q82 210 86 250 L104 384 Q0 402 -104 384 L-86 250 Q-82 210 -60 176 Q-50 110 -34 58Z", SUIT, OUTLINE),
              line([(-34, 230), (-46, 380)], SHIRT, 4), line([(0, 236), (0, 388)], SHIRT, 4), line([(34, 230), (46, 380)], SHIRT, 4),
              path("M-15 50 L15 50 L0 74Z", SKIN), line([(-28, 62), (-8, 66)], "#4a4753", 3), line([(28, 62), (8, 66)], "#4a4753", 3)]
    for side, limb in ((-1, arms), (1, other)):
        parts += [line([(side * 32, 74), *limb], "#4a4753", 25), line([(side * 32, 74), *limb], SUIT, 22), *fingers(*limb[-1], limb[0])]
    return parts + [group(0, 0, 0.55, face())]


def fingers(x, y, elbow):
    """A long hand that carries on the way the forearm points."""
    dx, dy = x - elbow[0], y - elbow[1]
    size = (dx * dx + dy * dy) ** 0.5 or 1
    dx, dy = dx / size, dy / size
    return [ellipse(round(x + dx * 8), round(y + dy * 8), 12, 12, SKIN),
            *[line([(round(x + dx * 10), round(y + dy * 10)), (round(x + dx * 38 - dy * k * 9), round(y + dy * 38 + dx * k * 9))], SKIN, 6) for k in (-1, 0, 1)]]


def side_head(x, y):
    return group(x, y, 1, [
        ellipse(-14, -44, 22, 18, HAIR), ellipse(-8, -8, 44, 44, HAIR), ellipse(8, 4, 36, 44, SKIN),
        path("M40 2 L58 20 L40 24Z", SKIN), ellipse(50, 14, 3.5, 3.5, "#8f6257"),
        path("M-34 -6 Q-10 -56 42 -24 Q14 -26 -4 14Z", HAIR),
        ellipse(29, -4, 9, 9, "#5b4a52"), ellipse(31, -4, 5, 6, EYE), line([(24, 32), (40, 30)], "#6d3f45", 4)])


def side():
    return [ellipse(8, 392, 30, 10, SHOE),
            path("M-26 58 Q6 46 28 62 Q60 130 58 190 Q74 230 78 384 Q0 402 -74 384 Q-66 250 -60 200 Q-52 110 -26 58Z", SUIT, OUTLINE),
            line([(0, 80), (-6, 172), (12, 270)], "#4a4753", 27), line([(0, 80), (-6, 172), (12, 270)], SUIT, 23), *fingers(12, 270, (-6, 172)), side_head(0, 0)]


def runner(hip, chest, head, arms, legs):
    """A side view in motion. The dress hides the legs down to the shins."""
    far, near = legs
    hem = [far[1], near[1]] if far[1][0] < near[1][0] else [near[1], far[1]]
    (lx, ly), (rx, ry) = hem
    parts = []
    for limb in legs:
        parts += [line([limb[0], limb[1]], SKIN, 18), ellipse(limb[1][0] + 8, limb[1][1] + 6, 24, 10, SHOE)]
    parts += [line([chest, *arms[0]], "#4a4753", 25), line([chest, *arms[0]], "#24222b", 21), *fingers(*arms[0][-1], arms[0][-2])]
    hx, hy = hip
    parts.append(path(f"M{chest[0] - 26} {chest[1] - 26} Q{chest[0]} {chest[1] - 40} {chest[0] + 26} {chest[1] - 24} "
                      f"Q{hx + 58} {hy - 40} {hx + 60} {hy + 10} L{rx + 20} {ry - 26} Q{hx} {max(ly, ry) - 6} {lx - 26} {ly - 34} "
                      f"L{hx - 62} {hy + 10} Q{hx - 56} {hy - 50} {chest[0] - 26} {chest[1] - 26}Z", SUIT, OUTLINE))
    parts += [line([chest, *arms[1]], "#4a4753", 26), line([chest, *arms[1]], SUIT, 22), *fingers(*arms[1][-1], arms[1][-2])]
    return parts + [side_head(*head)]


def limp(angle=0):
    """A Student with loose limbs, as a ragdoll."""
    return [f'<g transform="rotate({angle})">', line([(-10, 116), (-34, 150), (-20, 196)], "#5b6fa3", 22), line([(12, 116), (34, 158), (66, 172)], "#5b6fa3", 22),
            line([(0, 50), (0, 116)], STUDENT, 54), line([(-24, 46), (-62, 30), (-78, 64)], STUDENT_SKIN, 14),
            line([(24, 46), (58, 62), (60, 104)], STUDENT_SKIN, 14), ellipse(8, 2, 28, 31, STUDENT_SKIN),
            path("M-21 0 Q-18 -34 8 -33 Q34 -34 37 0 Q8 -18 -21 0Z", "#33261f"), "</g>"]


def student(glitch=False):
    body = [line([(-12, 120), (-14, 210)], "#30364a", 22), line([(12, 120), (14, 210)], "#30364a", 22),
            line([(0, 50), (0, 116)], STUDENT, 54), line([(-24, 46), (-38, 104)], STUDENT_SKIN, 14),
            line([(24, 46), (38, 104)], STUDENT_SKIN, 14), ellipse(0, 0, 28, 31, STUDENT_SKIN),
            path("M-29 -2 Q-26 -36 0 -35 Q26 -36 29 -2 Q0 -20 -29 -2Z", "#33261f"),
            ellipse(-10, 2, 3, 4, DARK), ellipse(10, 2, 3, 4, DARK)]
    if glitch:
        body += [rect(x, y, w, h, c) for x, y, w, h, c in (
            (-52, -18, 44, 9, "#63f0e4"), (6, 12, 52, 8, "#e85fd0"), (-60, 52, 50, 11, "#1b1b24"),
            (10, 74, 56, 10, "#63f0e4"), (-46, 112, 62, 9, "#e85fd0"), (0, 150, 48, 11, "#1b1b24"),
            (-50, 184, 40, 8, "#63f0e4"))]
    return body


def pixels(x, y, spread):
    colours = ("#63f0e4", "#e85fd0", STUDENT, "#dfe8ee")
    return [rect(x + round(i * 0.618 % 1 * spread - spread / 2), y + round(i * i * 0.381 % 1 * 190) - 95, 7 + i % 3 * 4, 7 + i % 3 * 4,
                 colours[i % 4], f'opacity="{0.35 + i % 5 * 0.13:.2f}"') for i in range(38)]


def hand(x, y, flip=1):
    return group(x, y, 1, [f'<g transform="scale({flip} 1)">', line([(-74, 116), (-30, 34)], "#4a4753", 36), line([(-74, 116), (-30, 34)], SUIT, 32),
                           ellipse(-14, 8, 28, 26, SKIN),
                           *[line([(-10, 4 + i * 9 - 14), (28, -12 + i * 11 - 10)], SKIN, 11) for i in range(4)], "</g>"])


def save(name, width, height, parts):
    (OUT / name).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}">'
        + rect(0, 0, width, height, "#3a3a46") + "".join(parts) + "</svg>\n")


def concept():
    parts = [text(40, 52, "The principal: concept sheet, second version", 30, anchor="start"),
             text(40, 80, "A draft, not final art. An invented character: stylised, unnatural, and never the butt of a joke.", 16, "#b9b9c6", "start")]
    parts += [group(190, 190, 1, front()), text(190, 628, "Front"), group(480, 190, 1, side()), text(480, 628, "Side"),
              group(860, 320, 1.35, face()), text(860, 508, "Face"),
              text(860, 540, "A long black dress to the ankles. Narrow collarbones. Arms that reach her knees.", 15, "#b9b9c6"),
              text(860, 562, "Small glowing eyes that never blink, pinned-up white-blonde hair, a wart on the nose.", 15, "#b9b9c6")]
    parts.append(text(40, 672, "Walking: she waddles from side to side", 19, EYE, "start"))
    for k, (label, tilt, feet, left, right) in enumerate((
        ("Tips left", -8, (0, -16), ((-66, 168), (-84, 262)), ((56, 172), (50, 268))),
        ("Middle", 0, (0, 0), ((-62, 170), (-70, 268)), ((62, 170), (70, 268))),
        ("Tips right", 8, (-16, 0), ((-56, 172), (-50, 268)), ((66, 168), (84, 262))),
    )):
        x = 40 + k * 130
        parts += [rect(x, 690, 120, 320, "#565664", 'rx="8"'), group(x + 60, 786, 0.46, [f'<g transform="rotate({tilt} 0 392)">', *front(left, right, feet), "</g>"]), text(x + 60, 1036, label, 14)]
    parts.append(text(450, 672, "Running: body upright, long arms flailing", 19, EYE, "start"))
    poses = [
        ("Arms thrown up and back", ((0, 190), (4, 86), (12, 0), [[(-58, 40), (-104, -40)], [(74, 30), (118, -56)]], [[(-34, 270), (-84, 330)], [(38, 270), (56, 348)]])),
        ("One whips forward", ((0, 184), (6, 80), (14, -6), [[(-70, 110), (-150, 60)], [(84, 90), (168, 118)]], [[(30, 262), (74, 322)], [(-20, 270), (-36, 344)]])),
        ("Both out of time", ((0, 190), (2, 86), (8, 0), [[(70, 16), (150, -20)], [(-50, 150), (-130, 196)]], [[(-30, 268), (-70, 336)], [(44, 262), (92, 318)]])),
    ]
    for k, (label, pose) in enumerate(poses):
        x = 450 + k * 240
        parts += [rect(x, 690, 230, 320, "#565664", 'rx="8"'), group(x + 112, 770, 0.58, runner(*pose)), text(x + 115, 1036, label, 14)]
    parts.append(text(40, 1068, "Movement drawn from scratch. No frames, poses, names or sounds taken from any show.", 15, "#b9b9c6", "start"))
    save("principal.svg", 1200, 1090, parts)


def panel(x, y, title, note, content, clip):
    return [f'<clipPath id="{clip}"><rect x="0" y="0" width="360" height="220"/></clipPath>',
            f'<g transform="translate({x} {y})"><g clip-path="url(#{clip})">', rect(0, 0, 360, 220, "#4b4b5a"),
            path("M0 220 L120 130 L240 130 L360 220Z", "#474556"), rect(120, 40, 120, 90, "#262631"), *content, "</g>",
            text(0, 246, title, 16, anchor="start"), text(0, 267, note, 13, "#a9a9b8", "start"), "</g>"]


def storyboard():
    wall = [rect(236, 0, 124, 220, "#5b594c"), rect(0, 176, 360, 44, "#474556")]
    floor = [rect(0, 0, 360, 220, "#3d3c49"), rect(0, 160, 360, 60, "#5a5870")]
    impact = lambda x, y: [line([(x + round(a * 22), y + round(b * 22)), (x + round(a * 44), y + round(b * 44))], "#ffe66b", 5) for a, b in ((-1, 0), (-0.7, -0.7), (0, -1), (-0.7, 0.7))]
    held = runner((0, 200), (4, 90), (10, 0), [[(70, 96), (128, 92)], [(72, 116), (128, 112)]], [[(-16, 280), (-20, 350)], [(18, 280), (22, 350)]])
    thrown = runner((0, 200), (4, 90), (10, 0), [[(70, 60), (140, 30)], [(76, 90), (150, 70)]], [[(-26, 280), (-46, 346)], [(26, 280), (44, 350)]])
    down = runner((0, 200), (4, 90), (10, 0), [[(70, 120), (120, 180)], [(76, 140), (130, 200)]], [[(-26, 280), (-46, 346)], [(26, 280), (44, 350)]])
    choose = [
        ("1. Held", "She has you by the shoulders and picks what to do.", [group(180, 66, 0.9, student()), hand(92, 150), hand(268, 150, -1)]),
        ("2. Left mouse: throw", "Where she looks decides: wall or floor.", [group(180, 66, 0.9, student()), hand(92, 150), hand(268, 150, -1), line([(236, 60), (318, 34)], "#ffe66b", 6), line([(236, 176), (318, 200)], "#ffe66b", 6), text(330, 24, "wall", 15, EYE), text(326, 214, "floor", 15, EYE)]),
        ("3. G: let go", "The Student is free, with a short head start.", [group(180, 66, 0.9, student()), hand(40, 176), hand(320, 176, -1), rect(160, 14, 40, 34, "#eee8d6", 'rx="5"'), text(180, 37, "G", 18, DARK)]),
    ]
    against = [
        ("4. Thrown at the wall", "The body goes loose the moment she lets go.", [*wall, group(70, 60, 0.42, thrown), group(196, 60, 0.42, limp(62))]),
        ("5. Hits it", "A dull thud and a puff of dust. No blood.", [*wall, group(56, 60, 0.42, thrown), *impact(232, 92), group(216, 66, 0.48, limp(12))]),
        ("6. Slides down, then gone", "Limp for a moment, then breaks into squares.", [*wall, group(56, 60, 0.42, held), group(200, 128, 0.42, limp(-28), 'opacity="0.55"'), *[f'<g transform="translate(96 62) scale(0.62)">', *pixels(180, 130, 150), "</g>"]]),
    ]
    ground = [
        ("7. Thrown to the floor", "When she looks down, or no wall is near.", [*floor, group(90, 44, 0.42, down), group(214, 70, 0.42, limp(80))]),
        ("8. Tumbles", "Arms and legs flop like a rag doll.", [*floor, group(66, 44, 0.42, held), *impact(228, 168), group(268, 160, 0.44, limp(96))]),
        ("9. Gone", "Nothing is left behind: no body and no marks.", [*floor, group(66, 44, 0.42, held), *[f'<g transform="translate(130 96) scale(0.62)">', *pixels(180, 110, 170), "</g>"]]),
    ]
    parts = [text(40, 50, "The finisher: storyboard, second version", 30, anchor="start"),
             text(40, 78, "A draft, not final art. No blood, no wounds, no weapon. The thrown Student goes limp, then vanishes.", 16, "#b9b9c6", "start")]
    for row, (heading, frames) in enumerate((("Her choice", choose), ("Against a wall", against), ("Onto the floor", ground))):
        parts.append(text(40, 122 + row * 326, heading, 19, "#ffe66b", "start"))
        for col, (title, note, content) in enumerate(frames):
            parts += panel(40 + col * 385, 138 + row * 326, title, note, content, f"c{row}{col}")
    save("finisher.svg", 1210, 1090, parts)


concept()
storyboard()
