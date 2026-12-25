"""Draws the concept sheet and finisher storyboard: python3 docs/concepts/draw.py"""

from pathlib import Path

OUT = Path(__file__).parent
SKIN, HAIR, SUIT, SHIRT, SHOE = "#e6d3c8", "#f3ecd2", "#4b4a5e", "#b9b4a6", "#25242c"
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


def front():
    return [
        line([(-26, 250), (-28, 372)], SKIN, 30), line([(26, 250), (28, 372)], SKIN, 30),
        ellipse(-32, 386, 25, 12, SHOE), ellipse(32, 386, 25, 12, SHOE),
        line([(-72, 82), (-100, 160), (-98, 236)], SUIT, 36), line([(72, 82), (100, 160), (98, 236)], SUIT, 36),
        ellipse(-98, 258, 15, 19, SKIN), ellipse(98, 258, 15, 19, SKIN),
        path("M-74 62 Q0 40 74 62 Q100 150 84 204 L78 302 Q0 316 -78 302 L-84 204 Q-100 150 -74 62Z", SUIT),
        path("M-24 54 L24 54 L0 130Z", SHIRT), line([(-86, 206), (86, 206)], "#393847", 6),
        ellipse(0, 158, 5, 5, SHIRT), ellipse(0, 184, 5, 5, SHIRT),
        path("M-50 302 l10 12 l9 -10 l10 9z", SUIT), group(0, 0, 0.55, face()),
    ]


def side_head(x, y):
    return group(x, y, 1, [
        ellipse(-14, -44, 22, 18, HAIR), ellipse(-8, -8, 44, 44, HAIR), ellipse(8, 4, 36, 44, SKIN),
        path("M40 2 L58 20 L40 24Z", SKIN), ellipse(50, 14, 3.5, 3.5, "#8f6257"),
        path("M-34 -6 Q-10 -56 42 -24 Q14 -26 -4 14Z", HAIR),
        ellipse(29, -4, 9, 9, "#5b4a52"), ellipse(31, -4, 5, 6, EYE), line([(24, 32), (40, 30)], "#6d3f45", 4)])


def side():
    return [
        line([(0, 250), (-4, 372)], SKIN, 32), ellipse(10, 386, 32, 12, SHOE),
        path("M-50 62 Q10 42 48 70 Q86 140 66 204 L58 302 Q0 314 -56 302 L-60 200 Q-72 120 -50 62Z", SUIT),
        line([(0, 88), (-10, 164), (8, 236)], "#3d3c4e", 36), ellipse(12, 258, 15, 19, SKIN), side_head(0, 0)]


def runner(hip, chest, head, arms, legs):
    """A side view in motion. Far limbs come first and are darker."""
    parts = [line([hip, *legs[0]], "#b9a59c", 26), line([chest, *arms[0]], "#35344a", 28), line([hip, *legs[1]], SKIN, 28)]
    for limb, colour in zip(legs, ("#414053", SUIT)):
        thigh = [hip[i] + (limb[0][i] - hip[i]) * 0.75 for i in (0, 1)]
        parts.append(line([hip, thigh], colour, 74))
    parts += [line([hip, chest], SUIT, 116), line([chest, *arms[1]], "#3d3c4e", 30)]
    for limb in legs:
        parts.append(ellipse(limb[-1][0] + 8, limb[-1][1] + 6, 24, 10, SHOE))
    for limb in arms:
        parts.append(ellipse(*limb[-1], 14, 14, SKIN))
    return parts + [side_head(*head)]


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
    return group(x, y, 1, [f'<g transform="scale({flip} 1)">', line([(-74, 116), (-30, 34)], SUIT, 58),
                           ellipse(-14, 8, 28, 26, SKIN),
                           *[line([(-10, 4 + i * 9 - 14), (28, -12 + i * 11 - 10)], SKIN, 11) for i in range(4)], "</g>"])


def save(name, width, height, parts):
    (OUT / name).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}">'
        + rect(0, 0, width, height, "#22222c") + "".join(parts) + "</svg>\n")


def concept():
    parts = [text(40, 52, "The principal: concept sheet", 30, anchor="start"),
             text(40, 80, "Approved concept, not final art. An invented character: stylised, unnatural, and never the butt of a joke.", 16, "#a9a9b8", "start")]
    parts += [group(190, 200, 1, front()), text(190, 630, "Front"), group(480, 200, 1, side()), text(480, 630, "Side"),
              group(860, 330, 1.45, face()), text(860, 530, "Face"),
              text(860, 560, "Small glowing eyes that never blink. The mouth stays closed.", 15, "#a9a9b8"),
              text(860, 582, "White-blonde hair pinned up, a wart on the nose, a worn skirt suit.", 15, "#a9a9b8")]
    poses = [
        ("1. She stops dead", ((0, 190), (0, 90), (6, 0), [[(-24, 150), (-30, 220)], [(20, 150), (26, 220)]],
                              [[(-14, 270), (-18, 340)], [(14, 270), (18, 340)]])),
        ("2. The body drops, the head stays level", ((0, 200), (54, 130), (96, 50), [[(10, 170), (-40, 230)], [(90, 200), (150, 226)]],
                              [[(-50, 250), (-96, 330)], [(50, 260), (36, 340)]])),
        ("3. Long, uneven strides", ((0, 190), (74, 134), (134, 66), [[(20, 90), (-46, 70)], [(120, 190), (190, 160)]],
                              [[(-66, 214), (-134, 270)], [(72, 226), (116, 330)]])),
        ("4. Arms swing out of time with the legs", ((0, 200), (76, 150), (138, 84), [[(110, 80), (168, 20)], [(20, 220), (-50, 250)]],
                              [[(60, 250), (10, 334)], [(-40, 270), (-112, 296)]])),
    ]
    for i, (label, pose) in enumerate(poses):
        x = 40 + i * 290
        parts += [rect(x, 670, 270, 330, "#2c2c38", 'rx="8"'), group(x + 112, 730, 0.68, runner(*pose)), text(x + 135, 1026, label, 14)]
    parts.append(text(40, 1064, "Chase run: drawn from scratch. No frames, poses, names or sounds taken from any show.", 15, "#a9a9b8", "start"))
    save("principal.svg", 1200, 1090, parts)


def panel(x, y, title, note, content, clip):
    return [f'<clipPath id="{clip}"><rect x="0" y="0" width="360" height="220"/></clipPath>',
            f'<g transform="translate({x} {y})"><g clip-path="url(#{clip})">', rect(0, 0, 360, 220, "#343442"),
            path("M0 220 L120 130 L240 130 L360 220Z", "#474556"), rect(120, 40, 120, 90, "#262631"), *content, "</g>",
            text(0, 246, title, 16, anchor="start"), text(0, 267, note, 13, "#a9a9b8", "start"), "</g>"]


def storyboard():
    glitch = [rect(0, y, 360, h, c, 'opacity="0.55"') for y, h, c in ((24, 8, "#63f0e4"), (70, 12, "#e85fd0"), (128, 7, "#63f0e4"), (176, 14, "#e85fd0"))]
    victim = [
        ("1. Grabbed", "The view turns smoothly to face her (0.3 s).",
         [group(180, 74, 0.62, front()), hand(66, 170), hand(294, 170, -1)]),
        ("2. Held", "She only stares. Her face stays 3 studs away or more.",
         [group(180, 96, 0.76, front()), hand(52, 176), hand(308, 176, -1)]),
        ("3. Deleted", "The picture breaks up, then fades to black.",
         [group(180, 96, 0.76, front(), 'opacity="0.35"'), *glitch, rect(0, 0, 360, 220, "#000", 'opacity="0.45"')]),
    ]
    chaser = [
        ("4. Grab", "Her hands close on the Student's shoulders.", [group(180, 66, 0.9, student()), hand(92, 150), hand(268, 150, -1)]),
        ("5. Finish", "The Student flickers in place. No pain, no wounds.", [group(180, 66, 0.9, student(True)), hand(92, 150), hand(268, 150, -1)]),
        ("6. Gone", "Coloured squares fade. Her hands are empty.", [*pixels(180, 118, 150), hand(92, 150), hand(268, 150, -1)]),
    ]
    held = runner((0, 200), (10, 90), (16, 0), [[(80, 100), (136, 96)], [(76, 120), (132, 118)]], [[(-16, 280), (-20, 350)], [(18, 280), (22, 350)]])
    beside = [
        ("7. From the side: held", "Both stay standing. Nobody is lifted, hit or thrown.", [group(110, 58, 0.42, held), group(196, 78, 0.58, student())]),
        ("8. From the side: vanished", "Nothing is left behind: no body and no marks.", [group(110, 58, 0.42, held), *pixels(200, 140, 70)]),
    ]
    parts = [text(40, 50, "The finisher: storyboard", 30, anchor="start"),
             text(40, 78, "Approved concept, not final art. No blood, no wounds, no weapon. The Student glitches and vanishes.", 16, "#a9a9b8", "start")]
    for row, (heading, frames) in enumerate((("Through the Student's eyes", victim), ("Through the principal's eyes", chaser), ("From the side", beside))):
        parts.append(text(40, 122 + row * 326, heading, 19, "#ffe66b", "start"))
        for col, (title, note, content) in enumerate(frames):
            parts += panel(40 + col * 385, 138 + row * 326, title, note, content, f"c{row}{col}")
    save("finisher.svg", 1210, 1090, parts)


concept()
storyboard()
