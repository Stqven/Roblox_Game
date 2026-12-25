#!/usr/bin/env python3
"""Draws the one-page look board: docs/concepts/school-style.svg.

Usage: python3 tools/kit/draw_board.py          write the board
       python3 tools/kit/draw_board.py --check  fail if the committed board is stale
"""

import math
import random
import sys

sys.dont_write_bytecode = True

import kit  # noqa: E402

OUT = kit.ROOT / "docs" / "concepts" / "school-style.svg"
PANEL_W, PANEL_H = 740, 420
NEAR = 2.0

GREY_METAL = (150, 154, 156)
DESK = (206, 170, 118)
DARK = (52, 56, 58)
SKY = (178, 208, 222)


def hexes(colour, shade=1.0):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(c * shade))) for c in colour)


def rect(x, y, w, h, colour, extra=""):
    return '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" %s/>' % (
        x, y, w, h, hexes(colour), extra)  # fmt: skip


def polygon(points, colour, extra=""):
    path = " ".join("%.1f,%.1f" % p for p in points)
    return '<polygon points="%s" fill="%s" %s/>' % (path, hexes(colour), extra)


def line(points, colour, width, extra=""):
    path = " ".join("%.1f,%.1f" % p for p in points)
    return (
        '<polyline points="%s" fill="none" stroke="%s" stroke-width="%.2f" '
        'stroke-linecap="round" stroke-linejoin="round" %s/>' % (path, hexes(colour), width, extra)
    )


def circle(x, y, r, colour, extra=""):
    return '<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s" %s/>' % (x, y, r, hexes(colour), extra)


def text(x, y, words, size=16, colour=kit.CREAM, anchor="middle", extra=""):
    return (
        '<text x="%.1f" y="%.1f" fill="%s" font-size="%.1f" text-anchor="%s" '
        'font-family="Helvetica, Arial, sans-serif" %s>%s</text>'
        % (x, y, hexes(colour), size, anchor, extra, words)
    )


def heron(x, y, size, colour):
    return "".join(
        polygon([(x + px * size / 100, y + py * size / 100) for px, py in shape], colour)
        for shape in kit.heron()
    )


class Room:
    """A one-point perspective view. x is right, y is up, z is negative going away."""

    def __init__(self, width, height, depth, eye=5.5, focal=400, horizon=0.5, side=0.0):
        self.half, self.height, self.depth = width / 2, height, depth
        self.eye, self.focal, self.horizon, self.side = eye, focal, horizon, side
        self.parts = []

    def point(self, x, y, z):
        scale = self.focal / max(-z, NEAR)
        return (
            PANEL_W / 2 + (x - self.side) * scale,
            PANEL_H * self.horizon - (y - self.eye) * scale,
        )

    def add(self, part):
        self.parts.append(part)

    def quad(self, corners, colour, extra=""):
        self.add(polygon([self.point(*c) for c in corners], colour, extra))

    def floor(self, x0, x1, z0, z1, colour, y=0, extra=""):
        self.quad([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], colour, extra)

    def wall(self, x, y0, y1, z0, z1, colour, extra=""):
        """On a plane of constant x."""
        self.quad([(x, y0, z0), (x, y0, z1), (x, y1, z1), (x, y1, z0)], colour, extra)

    def back(self, z, x0, x1, y0, y1, colour, extra=""):
        """Facing the viewer, on a plane of constant z."""
        self.quad([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], colour, extra)

    def line3(self, a, b, colour, studs, extra=""):
        (p, q) = (self.point(*a), self.point(*b))
        distance = max(-(a[2] + b[2]) / 2, NEAR)
        self.add(line([p, q], colour, max(0.5, studs * self.focal / distance), extra))

    def box(self, x0, x1, y0, y1, z0, z1, colour):
        """The faces of a box that the eye can see. z0 is the far side."""
        if x0 > self.side:
            self.wall(x0, y0, y1, z0, z1, tuple(c * 0.8 for c in colour))
        if x1 < self.side:
            self.wall(x1, y0, y1, z0, z1, tuple(c * 0.8 for c in colour))
        if y1 < self.eye:
            self.floor(x0, x1, z0, z1, tuple(c * 1.1 for c in colour), y1)
        if y0 > self.eye:
            self.floor(x0, x1, z0, z1, tuple(c * 0.7 for c in colour), y0)
        self.back(z1, x0, x1, y0, y1, colour)

    def words(self, corners, words, colour, weight="bold"):
        """Text stretched onto a flat quad, given as its top left, top right and bottom left."""
        tl, tr, bl = (self.point(*c) for c in corners)
        w, h = 100, 40
        matrix = (
            (tr[0] - tl[0]) / w, (tr[1] - tl[1]) / w,
            (bl[0] - tl[0]) / h, (bl[1] - tl[1]) / h, tl[0], tl[1],
        )  # fmt: skip
        size = min(36.0, 160.0 / max(len(words), 1))
        self.add(
            '<g transform="matrix(%s)">%s</g>'
            % (
                " ".join("%.4f" % m for m in matrix),
                text(50, 20 + size * 0.36, words, size, colour, extra='font-weight="%s"' % weight),
            )
        )

    def shell(self, wall, floor, ceiling=None):
        far = -self.depth
        half, height = self.half, self.height
        self.floor(-half, half, far, -NEAR, floor)
        self.back(far, -half, half, 0, height, wall)
        for x, shade in ((-half, 0.9), (half, 0.94)):
            self.wall(x, 0, height, far, -NEAR, tuple(c * shade for c in wall))
        if ceiling:
            self.floor(-half, half, far, -NEAR, ceiling, height)

    def floor_grid(self, step, colour, width=0.06, y=0):
        x = -self.half
        while x <= self.half + 0.01:
            self.line3((x, y, -self.depth), (x, y, -NEAR * 3), colour, width)
            self.line3((x, y, -NEAR * 3), (x, y, -NEAR), colour, width)
            x += step
        z = step
        while z < self.depth:
            if z > NEAR:
                self.line3((-self.half, y, -z), (self.half, y, -z), colour, width)
            z += step

    def speckle(self, count, colours, seed, y=0):
        rng = random.Random(seed)
        for _ in range(count):
            x, z = rng.uniform(-self.half, self.half), -rng.uniform(5, self.depth)
            px, py = self.point(x, y, z)
            self.add(circle(px, py, 0.035 * self.focal / -z, rng.choice(colours)))

    def band(self, y0=3.5, y1=5.5, colour=kit.TEAL, sides=(-1, 1)):
        self.back(-self.depth, -self.half, self.half, y0, y1, colour)
        for side in sides:
            x = side * self.half
            self.wall(x, y0, y1, -self.depth, -NEAR, tuple(c * 0.92 for c in colour))

    def trim(self):
        self.band(0, 0.5, kit.RUBBER)

    def stain(self, x, z, radius, seed):
        """A pale tea stain on the ceiling."""
        rng = random.Random(seed)
        for shade, size in ((1.0, 1.0), (0.93, 0.72), (1.0, 0.55)):
            colour = tuple(max(c * shade, low) for c, low in zip(kit.STAIN, kit.STAIN_DARKEST))
            points = []
            for i in range(18):
                angle = i / 18 * math.tau
                r = radius * size * rng.uniform(0.8, 1.15)
                points.append((x + r * math.cos(angle), self.height, z + r * math.sin(angle)))
            self.quad(points, colour)

    def marker(self, number, x, y, z):
        px, py = self.point(x, y, z)
        px, py = max(18, min(PANEL_W - 18, px)), max(18, min(PANEL_H - 18, py))
        self.add(circle(px, py, 13, kit.GOLD, 'stroke="%s" stroke-width="2.5"' % hexes(kit.INK)))
        self.add(text(px, py + 5.5, str(number), 16, kit.INK, extra='font-weight="bold"'))


def ceiling_tiles(room, worn, light_z, dead=()):
    colour = (150, 148, 138)
    room.floor_grid(4, colour, 0.1, room.height)
    for index, (x, z) in enumerate(light_z):
        light = (168, 168, 160) if index in dead else (252, 250, 232)
        room.floor(x - 2, x + 2, z - 2, z + 2, light, room.height - 0.02)


def lockers(room, side, z_near, count, first, worn, dented=None):
    """A bank on a side wall. Numbers rise from the viewer's left to right."""
    x = side * room.half
    base = kit.LOCKER_WORN if worn else kit.TEAL
    plate = kit.WORN_PLATE if worn else kit.CREAM
    rng = random.Random(first)
    z_far = z_near - count * 1.5
    face = x - side * 0.05
    room.wall(x, 0, 7, z_far, z_near, tuple(c * 0.6 for c in base))
    room.wall(face, 0, 0.45, z_far, z_near, tuple(c * 0.45 for c in base))
    for i in range(count):
        # The viewer's left is the near end of a left wall and the far end of a right wall.
        a = z_near - i * 1.5 - 0.75 if side < 0 else z_far + i * 1.5 + 0.75
        z0, z1 = a - 0.7, a + 0.7
        number = first + i
        dent = number == dented
        lean = 0.14 if dent else 0.0
        half = 0.625 if dent else 0.7
        corners = [(face, 0.5, a - half), (face, 0.5, a + half),
                   (face, 6.8, a + half + lean), (face, 6.8, a - half + lean)]  # fmt: skip
        room.quad(corners, tuple(c * (0.98 if i % 2 else 1.06) for c in base))
        for y in (6.1, 6.3, 6.5):
            room.line3((face, y, a - 0.45), (face, y, a + 0.45), tuple(c * 0.45 for c in base), 0.08)
        hz = a - side * -0.5 if side < 0 else a + 0.5
        room.wall(face, 3.3, 3.9, hz - 0.08, hz + 0.08, (196, 200, 200))
        room.wall(face, 4.87, 5.72, a - 0.65, a + 0.65, plate)
        left, right = (a + 0.65, a - 0.65) if side < 0 else (a - 0.65, a + 0.65)
        room.words(
            [(face, 5.72, left), (face, 5.72, right), (face, 4.87, left)], str(number), kit.INK
        )
        if dent:
            room.quad([(face, 1.6, z0 + 0.3), (face, 2.1, z1 - 0.2), (face, 2.9, z1 - 0.35),
                       (face, 2.6, z0 + 0.45)], tuple(c * 0.62 for c in base))  # fmt: skip
            room.line3((face, 2.6, z0 + 0.45), (face, 2.9, z1 - 0.35), (130, 168, 164), 0.09)
        if worn:
            for _ in range(3):
                y, z = rng.uniform(0.8, 4.4), rng.uniform(z0 + 0.2, z1 - 0.5)
                room.line3((face, y, z), (face, y + rng.uniform(-0.25, 0.3), z + 0.35),
                           (142, 176, 172), 0.035)  # fmt: skip


def scuffs(room, seed, count, area, colour, length=1.6, opacity=0.6):
    """Short curved marks, as shoes and chair legs leave."""
    rng = random.Random(seed)
    x0, x1, z0, z1 = area
    for _ in range(count):
        x, z = rng.uniform(x0, x1), rng.uniform(z0, z1)
        dx, bend = rng.uniform(-length, length), rng.uniform(-0.45, 0.45)
        points = [(x + dx * t, 0, z + bend * 4 * t * (1 - t)) for t in (0, 0.25, 0.5, 0.75, 1)]
        for a, b in zip(points, points[1:]):
            room.line3(a, b, colour, 0.06, 'opacity="%.2f"' % opacity)


def dull(room, seed, count, area, colour):
    rng = random.Random(seed)
    x0, x1, z0, z1 = area
    for _ in range(count):
        x, z, r = rng.uniform(x0, x1), rng.uniform(z0, z1), rng.uniform(0.7, 1.8)
        points = [(x + r * math.cos(i / 10 * math.tau) * rng.uniform(0.6, 1.2), 0,
                   z + r * math.sin(i / 10 * math.tau) * rng.uniform(0.6, 1.2)) for i in range(10)]  # fmt: skip
        room.quad(points, colour, 'opacity="0.55"')


def hallway(worn):
    wall = kit.SURFACES["wall"]["worn" if worn else "clean"]
    tile = kit.SURFACES["vct"]["worn" if worn else "clean"]
    ceiling = kit.SURFACES["ceiling"]["worn" if worn else "clean"]
    room = Room(20, 14, 40, eye=6, focal=360, horizon=0.55, side=-1.5)
    room.shell(wall, tile, ceiling)
    room.speckle(700, [(120, 114, 102), (206, 200, 186)], 3)
    room.floor_grid(2, tuple(c * 0.82 for c in tile))
    for side in (-1, 1):
        room.floor(side * 7, side * 8, -40, -NEAR, kit.TEAL)
    ceiling_tiles(room, worn, [(0, -10), (0, -22), (0, -34)])
    room.band(colour=kit.TEAL)
    room.trim()
    # The picture puts the worn bank nearest, so the dented locker can be seen.
    lockers(room, -1, -25, 8, 101, False)
    lockers(room, -1, -8.5, 8, 109, worn, dented=113 if worn else None)
    # Right wall: a door with its room sign, a window, then more lockers.
    room.wall(10, 0, 10.2, -20.4, -13.6, (140, 128, 104))
    room.wall(9.97, 0, 9.8, -20, -14, (188, 146, 96))
    room.wall(9.94, 5.6, 8.4, -19, -17, SKY)
    room.wall(9.9, 4.2, 4.6, -15.2, -14.6, (200, 204, 204))
    room.wall(9.9, 10.5, 12.1, -20, -14, kit.CREAM)
    room.words([(9.9, 12.1, -20), (9.9, 12.1, -14), (9.9, 10.5, -20)], "ROOM 12", kit.INK)
    room.wall(9.97, 3.5, 7.5, -28, -22.5, (96, 116, 124))
    room.line3((9.9, 3.5, -25.2), (9.9, 7.5, -25.2), kit.CREAM, 0.15)
    lockers(room, 1, -29, 8, 117, False)
    # Far end.
    room.back(-39.9, -5.5, 5.5, 8.3, 12.7, kit.TEAL)
    room.back(-39.8, -5.2, 5.2, 8.55, 8.75, kit.GOLD)
    for y, words, colour in ((12.2, kit.SCHOOL_NAME.upper(), kit.CREAM),
                             (10.5, "HOME OF THE %s" % kit.MASCOT.upper(), kit.CREAM)):  # fmt: skip
        room.words([(-4.9, y, -39.7), (4.9, y, -39.7), (-4.9, y - 1.6, -39.7)], words, colour)
    px, py = room.point(-1.8, 7.9, -39.7)
    room.add(heron(px, py, 3.8 * room.focal / 39.7, kit.TEAL))
    if worn:
        room.stain(3.6, -16, 1.9, 11)
        rng = random.Random(5)
        for z, y, r in ((-24.0, 12.0, 2.3), (-28.6, 10.9, 1.5), (-20.4, 13.0, 1.0),
                        (-31.5, 12.4, 1.2), (-26.4, 9.9, 0.8)):  # fmt: skip
            points = [(9.95, y + r * 0.8 * math.sin(i / 9 * math.tau) * rng.uniform(0.55, 1.2),
                       z + r * math.cos(i / 9 * math.tau) * rng.uniform(0.6, 1.4)) for i in range(9)]  # fmt: skip
            room.quad(points, (150, 148, 138))
            for a, b in zip(points[1:5], points[2:6]):
                room.line3(a, b, (246, 244, 236), 0.16)
        room.line3((9.9, 13.6, -18), (9.9, 12.6, -21.4), (128, 124, 112), 0.09)
        room.line3((9.9, 12.6, -21.4), (9.9, 12.9, -22.6), (128, 124, 112), 0.07)
        scuffs(room, 8, 14, (-6, 6, -22, -9), (196, 190, 176))
        room.marker(1, 6.2, 14, -16)
        room.marker(2, 9.8, 8.6, -24)
        room.marker(3, -9.9, 7.7, -14.6)
    return room


def desk(room, x, z, worn):
    top = (190, 160, 112) if worn else DESK
    for dx, dz in ((-1.3, -0.8), (1.3, -0.8), (-1.3, 0.8), (1.3, 0.8)):
        room.line3((x + dx, 0, z + dz), (x + dx, 2.5, z + dz), GREY_METAL, 0.14)
    room.box(x - 1.5, x + 1.5, 2.5, 2.8, z - 1, z + 1, top)
    # The chair, on the viewer's side.
    for dx in (-0.7, 0.7):
        room.line3((x + dx, 0, z + 1.9), (x + dx, 1.6, z + 1.9), DARK, 0.14)
    room.box(x - 0.85, x + 0.85, 1.5, 1.75, z + 1.3, z + 2.3, kit.TEAL)
    room.box(x - 0.85, x + 0.85, 2.3, 3.5, z + 2.2, z + 2.35, kit.TEAL)


def classroom(worn):
    wall = kit.SURFACES["wall"]["worn" if worn else "clean"]
    tile = kit.SURFACES["vct"]["worn" if worn else "clean"]
    ceiling = kit.SURFACES["ceiling"]["worn" if worn else "clean"]
    room = Room(28, 14, 30, eye=7.6, focal=350, horizon=0.5)
    room.shell(wall, tile, ceiling)
    room.speckle(600, [(120, 114, 102), (206, 200, 186)], 4)
    room.floor_grid(2, tuple(c * 0.82 for c in tile))
    ceiling_tiles(room, worn, [(-6, -14), (6, -14), (-6, -24), (6, -24)])
    room.band()
    room.trim()
    # Whiteboard, with today's lesson, and a clock and flag-free pennant beside it.
    room.back(-29.9, -9.4, 7.4, 3.8, 10.4, GREY_METAL)
    room.back(-29.8, -9.1, 7.1, 4.1, 10.1, (250, 251, 250))
    room.back(-29.7, -9.4, 7.4, 3.5, 3.9, GREY_METAL)
    for y, words in ((9.8, "HOMEROOM - ROOM 12"), (8.0, "Read pages 14 to 19"),
                     (6.4, "3x + 4 = 19")):  # fmt: skip
        room.words([(-8, y, -29.6), (4, y, -29.6), (-8, y - 1.4, -29.6)], words, (30, 70, 110), "normal")
    px, py = room.point(10.4, 10.4, -29.8)
    room.add(circle(px, py, 15, (250, 250, 246), 'stroke="%s" stroke-width="3"' % hexes(DARK)))
    room.add(line([(px, py - 10), (px, py), (px + 7, py + 2)], DARK, 2))
    room.quad([(9, 8.4, -29.8), (13.4, 7.4, -29.8), (9, 6.4, -29.8)], kit.GOLD)
    # Windows on the right wall, a notice board on the left.
    for z in (-13, -22):
        room.wall(13.95, 3.8, 10.8, z - 3.6, z + 3.6, kit.CREAM)
        room.wall(13.9, 4.1, 10.5, z - 3.3, z + 3.3, SKY)
        room.wall(13.85, 4.1, 5.8, z - 3.3, z + 3.3, (126, 158, 112))
        room.line3((13.8, 4.1, z), (13.8, 10.5, z), kit.CREAM, 0.2)
        room.line3((13.8, 7.6, z - 3.3), (13.8, 7.6, z + 3.3), kit.CREAM, 0.2)
    room.wall(-13.95, 5.6, 10.2, -23, -12, (184, 156, 112))
    for i, colour in enumerate(((244, 240, 224), kit.GOLD, (170, 204, 216), (244, 240, 224))):
        room.wall(-13.9, 6.3 + i % 2 * 1.2, 8.6 + i % 2 * 1.2, -22.3 + i * 2.6, -20.4 + i * 2.6, colour)
    # Teacher's desk, then the students' desks, far to near.
    room.box(6, 12, 0, 3.2, -27.5, -25, (150, 128, 98))
    for z in (-21.5, -15.5, -9.8):
        for x in (-8, 0, 8):
            desk(room, x, z, worn)
    if worn:
        room.stain(-4.6, -13.5, 2.0, 21)
        scuffs(room, 9, 26, (-6, -2, -22, -8), (212, 206, 190))
        scuffs(room, 10, 18, (2, 6, -22, -8), (212, 206, 190))
        dull(room, 12, 6, (-10, 10, -13, -7), (160, 156, 146))
        crack = [(-13.9, 13.9, -17), (-13.9, 12.4, -18.4), (-13.9, 12.0, -17.9),
                 (-13.9, 10.9, -19.8), (-13.9, 10.4, -19.5)]  # fmt: skip
        for a, b in zip(crack, crack[1:]):
            room.line3(a, b, (112, 108, 98), 0.12)
        room.line3(crack[1], (-13.9, 11.6, -20.4), (122, 118, 108), 0.08)
        room.marker(1, -2.2, 14, -13.5)
        room.marker(2, -4.2, 0.2, -9)
        room.marker(3, -13.9, 11.2, -16.2)
    return room


def gym(worn):
    wall = kit.SURFACES["wall"]["worn" if worn else "clean"]
    wood = kit.SURFACES["gymwood"]["worn" if worn else "clean"]
    room = Room(40, 22, 46, eye=8, focal=345, horizon=0.64)
    room.shell(wall, wood)
    # The open roof: a dark deck, then deep trusses across it.
    room.floor(-20, 20, -46, -NEAR, (86, 92, 92), 24)
    for side in (-20, 20):
        room.wall(side, 22, 24, -46, -NEAR, (100, 104, 102))
    room.back(-46, -20, 20, 22, 24, (100, 104, 102))
    rng = random.Random(31)
    for i in range(-19, 20):
        tone = tuple(c * rng.uniform(0.92, 1.08) for c in wood)
        room.floor(i, i + 1, -46, -NEAR, tone)
        z = -rng.uniform(5, 16)
        while z > -46:
            room.line3((i, 0, z), (i + 1, 0, z), tuple(c * 0.7 for c in wood), 0.06)
            z -= rng.uniform(8, 15)
        room.line3((i, 0, -46), (i, 0, -6), tuple(c * 0.8 for c in wood), 0.04)
    # Court lines.
    for x in (-15, 15):
        room.line3((x, 0, -43), (x, 0, -8), kit.CREAM, 0.3)
        room.line3((x, 0, -8), (x, 0, -4), kit.CREAM, 0.3)
    for z in (-43, -15):
        room.line3((-15, 0, z), (15, 0, z), kit.CREAM, 0.3)
    room.floor(-5, 5, -43, -31, kit.TEAL, 0, 'opacity="0.75" stroke="#eee8d6" stroke-width="3"')
    arc = [(5 * math.cos(a / 20 * math.pi), 0, -31 + 4 * math.sin(a / 20 * math.pi)) for a in range(21)]
    for a, b in zip(arc, arc[1:]):
        room.line3(a, b, kit.CREAM, 0.25)
    # Wall pads, hoop, banner and bleachers.
    for i in range(10):
        room.back(-45.9, -15 + i * 3, -12.2 + i * 3, 0, 6, kit.TEAL)
    room.box(-0.4, 0.4, 0, 9, -41, -40, GREY_METAL)
    room.back(-39, -4.2, 4.2, 8.6, 14, (246, 248, 248))
    room.back(-38.9, -1.6, 1.6, 9.4, 11.8, DARK)
    room.back(-38.8, -1.3, 1.3, 9.7, 11.5, (246, 248, 248))
    rim = [(1.5 * math.cos(a / 16 * math.tau), 9.4, -37.4 + 1.5 * math.sin(a / 16 * math.tau)) for a in range(17)]
    for a, b in zip(rim, rim[1:]):
        room.line3(a, b, (214, 160, 40), 0.25)
    for i in range(0, 16, 2):
        room.line3(rim[i], (rim[i][0] * 0.55, 7.4, -37.4 + (rim[i][2] + 42.4) * 0.55), (250, 250, 250), 0.06)
    room.back(-45.8, -17, -7.5, 11, 18, kit.TEAL)
    room.words([(-15, 17.6, -45.7), (-9.5, 17.6, -45.7), (-15, 14.8, -45.7)], "GO", kit.CREAM)
    room.words([(-16.3, 14.6, -45.7), (-8.2, 14.6, -45.7), (-16.3, 11.6, -45.7)], kit.MASCOT.upper(), kit.GOLD)
    px, py = room.point(9, 18.5, -45.8)
    room.add(heron(px, py, 8 * room.focal / 45.8, kit.TEAL))
    for step in range(3, -1, -1):
        x0 = 13.5 + step * 1.6
        room.box(x0, 20, step * 1.3, step * 1.3 + 0.5, -38, -12, (170, 174, 176))
        room.box(x0, x0 + 1.4, step * 1.3 + 0.5, step * 1.3 + 0.85, -38, -12, (196, 150, 96))
    lamps = [(-9, -36), (9, -36), (-9, -24), (9, -24), (-9, -14), (9, -14)]
    for z in (-38, -29, -20, -12):
        room.line3((-20, 23.6, z), (20, 23.6, z), kit.ROOF_BEAM, 0.55)
        room.line3((-20, 20.8, z), (20, 20.8, z), kit.ROOF_BEAM, 0.55)
        for i in range(-10, 10):
            a, b = (i * 2, 20.8, z), ((i + 1) * 2, 23.6, z)
            if i % 2:
                a, b = (i * 2, 23.6, z), ((i + 1) * 2, 20.8, z)
            room.line3(a, b, kit.ROOF_BEAM, 0.25)
    for index, (x, z) in enumerate(lamps):
        dead = worn and index == 2
        room.line3((x, 22, z), (x, 19.6, z), DARK, 0.12)
        room.box(x - 1.5, x + 1.5, 18.8, 19.6, z - 1, z + 1, (80, 84, 84))
        room.floor(x - 1.3, x + 1.3, z - 0.9, z + 0.9, (96, 100, 100) if dead else (255, 250, 214), 18.78)
        if not dead:
            px, py = room.point(x, 19, z)
            room.add(circle(px, py, 2.6 * room.focal / -z, (255, 248, 200), 'opacity="0.22"'))
    if worn:
        scuffs(room, 40, 70, (-11, 11, -28, -7), (240, 226, 200), 2.6, 0.85)
        # Dust: a grey film high up, thickest under the roof, with streaks and cobwebs.
        for y, opacity in ((13.5, 0.1), (15.5, 0.12), (17.5, 0.14), (19.5, 0.18)):
            room.back(-45.75, -20, 20, y, 22, (120, 112, 90), 'opacity="%.2f"' % opacity)
        dust = random.Random(41)
        for _ in range(46):
            x, y = dust.uniform(-19.5, 19.5), dust.uniform(16, 21.9)
            room.line3((x, y, -45.7), (x, y - dust.uniform(1, 4), -45.7), (128, 120, 100), 0.22, 'opacity="0.45"')
        for x, way in ((-20, 1), (20, -1)):
            for end in (6, 4.2, 2.2):
                room.line3((x, 22 - end, -45.6), (x + way * (7 - end), 22, -45.6), (245, 245, 240), 0.09)
            for r in (2, 3.6, 5.2):
                room.line3((x, 22 - r, -45.6), (x + way * r, 22, -45.6), (245, 245, 240), 0.06)
        room.marker(1, -4.5, 0.2, -11)
        room.marker(2, 14.5, 16.5, -45)
        room.marker(3, -9, 17.4, -24)
    return room


def office(worn):
    wall = kit.SURFACES["wall"]["worn" if worn else "clean"]
    tile = kit.SURFACES["vct"]["worn" if worn else "clean"]
    ceiling = kit.SURFACES["ceiling"]["worn" if worn else "clean"]
    room = Room(22, 13, 22, eye=7.2, focal=370, horizon=0.5)
    room.shell(wall, tile, ceiling)
    room.speckle(450, [(120, 114, 102), (206, 200, 186)], 6)
    room.floor_grid(2, tuple(c * 0.82 for c in tile))
    ceiling_tiles(room, worn, [(0, -12), (0, -20)])
    room.band()
    room.trim()
    # Back wall: a window with blinds, framed certificates and the school heron.
    room.back(-21.9, -3.8, 3.8, 6, 11.2, kit.CREAM)
    room.back(-21.8, -3.5, 3.5, 6.3, 10.9, SKY)
    for i in range(9):
        room.back(-21.7, -3.5, 3.5, 7.5 + i * 0.4, 7.72 + i * 0.4, (224, 222, 210))
    for x, y in ((5.2, 8.6), (7.8, 8.6), (6.5, 6.2)):
        room.back(-21.8, x - 1, x + 1, y - 0.8, y + 0.8, DARK)
        room.back(-21.7, x - 0.8, x + 0.8, y - 0.6, y + 0.6, (244, 240, 224))
    room.back(-21.8, -9.8, -5.4, 6.4, 11, kit.TEAL)
    px, py = room.point(-9.5, 10.8, -21.7)
    room.add(heron(px, py, 3.8 * room.focal / 21.7, kit.CREAM))
    # Filing cabinets against the left wall.
    for z in (-19.5, -16.4, -13.3):
        room.box(-11, -8.6, 0, 6.4, z - 1.4, z + 1.4, (158, 166, 166))
        for i in range(4):
            y = 0.3 + i * 1.5
            room.wall(-8.58, y, y + 1.3, z - 1.2, z + 1.2, (172, 180, 180))
            room.line3((-8.55, y + 0.95, z - 0.35), (-8.55, y + 0.95, z + 0.35), DARK, 0.14)
            room.wall(-8.55, y + 0.45, y + 0.75, z - 0.4, z + 0.4, kit.CREAM)
    # A shelf of binders and a trophy on the right wall.
    for y in (6.2, 8.8):
        room.box(9.6, 11, y, y + 0.25, -20, -9, (150, 128, 98))
        rng = random.Random(int(y * 10))
        z = -19.6
        while z < -13:
            colour = rng.choice((kit.TEAL, kit.GOLD, (90, 110, 150), kit.CREAM, (100, 128, 96)))
            room.box(9.9, 11, y + 0.25, y + 0.25 + rng.uniform(1.4, 1.9), z, z + 0.55, colour)
            z += 0.75
    room.box(10, 10.8, 6.45, 6.75, -11.8, -10.8, DARK)
    room.box(10.25, 10.55, 6.75, 7.5, -11.45, -11.15, kit.GOLD)
    room.box(9.9, 10.9, 7.5, 8.3, -11.9, -10.7, kit.GOLD)
    # The principal's chair and desk.
    room.box(-1.4, 1.4, 1.8, 6, -18.3, -17.8, (60, 66, 72))
    room.box(-1.4, 1.4, 1.8, 2.3, -17.8, -16, (60, 66, 72))
    top = (168, 140, 104) if worn else (176, 144, 104)
    room.box(-4.6, 4.6, 0, 3, -15.2, -12.6, tuple(c * 0.86 for c in top))
    room.box(-5, 5, 3, 3.4, -15.4, -12.3, top)
    room.back(-12.55, -1.7, 1.7, 1.5, 2.5, kit.CREAM)
    room.words([(-1.7, 2.5, -12.5), (1.7, 2.5, -12.5), (-1.7, 1.5, -12.5)], "PRINCIPAL", kit.INK)
    room.box(-3.8, -2.4, 3.4, 3.65, -14.4, -13.2, (246, 244, 236))
    room.box(2.4, 2.7, 3.4, 4.7, -14, -13.7, DARK)
    room.box(1.8, 3.3, 4.6, 5.2, -14.3, -13.5, kit.TEAL)
    if worn:
        room.stain(-3.4, -12.5, 1.7, 51)
        # Faded paint: the wall has paled, so where frames hung is now darker, with the nail left.
        ghost = (166, 161, 143)
        for x0, x1, y0, y1 in ((-4.8, -2.2, 11.4, 12.7), (4.4, 6.2, 9.9, 11.8), (7.3, 10.2, 10, 12.2)):
            room.back(-21.8, x0, x1, y0, y1, ghost)
            px, py = room.point((x0 + x1) / 2, y1 + 0.35, -21.7)
            room.add(circle(px, py, 2.6, kit.INK))
        for z0, z1, y0, y1 in ((-12.6, -9.8, 7.4, 10.6), (-17, -14, 8, 11.2)):
            room.wall(-10.96, y0, y1, z0, z1, ghost)
            px, py = room.point(-10.9, y1 + 0.35, (z0 + z1) / 2)
            room.add(circle(px, py, 3, kit.INK))
        # Dust: a grey film over the shelves and what is on them, and cobwebs.
        for y in (6.45, 9.05):
            room.wall(9.55, y - 0.25, y + 0.2, -20, -9, (206, 204, 196))
            room.wall(9.85, y + 0.2, y + 2, -20, -12.9, (176, 172, 160), 'opacity="0.42"')
        dust = random.Random(53)
        for _ in range(120):
            y = dust.choice((6.5, 9.1))
            px, py = room.point(9.52, y + dust.uniform(-0.2, 0.15), dust.uniform(-19, -9.2))
            room.add(circle(px, py, dust.uniform(0.6, 1.5), (132, 128, 116)))
        web = (250, 250, 246)
        for end in ((9.5, 12.6, -13.5), (9.5, 10.6, -13), (9.5, 9.05, -12), (9.5, 9.05, -10)):
            room.line3((9.5, 12.8, -9.1), end, web, 0.035)
        for t in (0.35, 0.65, 0.9):
            corners = ((9.5, 12.6, -13.5), (9.5, 10.6, -13), (9.5, 9.05, -12), (9.5, 9.05, -10))
            ring = [(9.5, 12.8 + (y - 12.8) * t, -9.1 + (z + 9.1) * t) for _, y, z in corners]
            for a, b in zip(ring, ring[1:]):
                room.line3(a, b, web, 0.025)
        room.marker(1, -6, 13, -12.5)
        room.marker(2, -10.9, 11.8, -11.2)
        room.marker(3, 9.5, 5.3, -10)
    return room


VIEWS = (
    ("Hallway", hallway, ("Stained tile", "Peeling paint", "Dented locker")),
    ("Classroom", classroom, ("Stained tile", "Scuffed floor", "Wall crack")),
    ("Gymnasium", gym, ("Scratched floor", "Dusty high wall", "One dead light")),
    ("Principal's office", office, ("Stained tile", "Faded paint", "Dust on a shelf")),
)


def surface_sample(key, finish, x, y, w, h):
    surface = kit.SURFACES[key]
    colour = surface[finish]
    rng = random.Random(key)
    parts = [rect(x, y, w, h, colour)]
    dark = tuple(c * 0.8 for c in colour)
    pale = tuple(c + (255 - c) * 0.5 for c in colour)
    if key in ("vct", "ceiling"):
        for _ in range(110):
            parts.append(circle(x + rng.uniform(2, w - 2), y + rng.uniform(2, h - 2), 1, rng.choice((dark, pale))))
    if key in ("vct", "ceiling", "cafetile"):
        step = {"vct": 34, "ceiling": 34, "cafetile": 17}[key]
        for i in range(1, int(w // step) + 1):
            parts.append(line([(x + i * step, y), (x + i * step, y + h)], dark, 1.4))
        for i in range(1, int(h // step) + 1):
            parts.append(line([(x, y + i * step), (x + w, y + i * step)], dark, 1.4))
    if key == "gymwood":
        for i in range(8):
            parts.append(rect(x + i * w / 8, y, w / 8, h, tuple(c * rng.uniform(0.9, 1.1) for c in colour)))
            joint = y + rng.uniform(10, h - 10)
            parts.append(line([(x + i * w / 8, joint), (x + (i + 1) * w / 8, joint)], dark, 1.2))
    if key == "locker":
        parts.append(rect(x + w * 0.12, y + 4, w * 0.76, h - 8, tuple(c * 1.1 for c in colour)))
        for i in range(3):
            parts.append(line([(x + 18, y + 14 + i * 8), (x + w - 18, y + 14 + i * 8)], dark, 2.5))
    if finish == "worn":
        if key == "wall":
            parts.append(line([(x + 8, y + 12), (x + 24, y + 34), (x + 22, y + 46), (x + 40, y + 70), (x + 38, y + 82)], (130, 126, 114), 1.2))
        elif key == "ceiling":
            parts.append(circle(x + w * 0.62, y + h * 0.4, 17, kit.STAIN))
            parts.append(circle(x + w * 0.55, y + h * 0.5, 12, kit.STAIN))
        else:
            for _ in range(9):
                sx, sy = x + rng.uniform(6, w - 28), y + rng.uniform(6, h - 12)
                parts.append(line([(sx, sy), (sx + rng.uniform(8, 22), sy + rng.uniform(-6, 6))], pale, 1.4))
    return "".join(parts)


def footer(top):
    out = [text(40, top + 24, "Surfaces: clean, then worn", 20, anchor="start")]
    for i, (key, surface) in enumerate(kit.SURFACES.items()):
        x = 40 + i % 3 * 325
        y = top + 42 + i // 3 * 128
        for n, finish in enumerate(kit.FINISHES):
            out.append(surface_sample(key, finish, x + n * 112, y, 104, 90))
        out.append(text(x, y + 110, surface["label"], 15, anchor="start"))
    # One locker, 40 pixels to the stud.
    x, base, s = 1080, top + 290, 36
    out.append(text(1040, top + 24, "Locker (studs)", 20, anchor="start"))
    out.append(rect(x, base - 7 * s, 1.5 * s, 7 * s, tuple(c * 0.6 for c in kit.TEAL)))
    out.append(rect(x + 0.05 * s, base - 6.8 * s, 1.4 * s, 6.3 * s, kit.TEAL))
    out.append(rect(x, base - 0.5 * s, 1.5 * s, 0.5 * s, tuple(c * 0.45 for c in kit.TEAL)))
    for y in (6.1, 6.3, 6.5):
        out.append(rect(x + 0.3 * s, base - (y + 0.04) * s, 0.9 * s, 0.08 * s, kit.INK))
    out.append(rect(x + 0.1 * s, base - 5.725 * s, 1.3 * s, 0.85 * s, kit.CREAM))
    out.append(text(x + 0.75 * s, base - 5.05 * s, "113", 0.72 * s, kit.INK, extra='font-weight="bold"'))
    out.append(rect(x + 1.18 * s, base - 3.9 * s, 0.15 * s, 0.6 * s, (196, 200, 200)))
    for y, words in ((6.3, "3 slats 0.9 x 0.08"), (5.3, "Plate 1.3 x 0.85, centre 5.3"),
                     (3.6, "Handle 0.15 x 0.6 at 3.6"), (1.8, "Door 1.4 wide, 0.5 to 6.8"),
                     (0.25, "Kick plate 0 to 0.5")):  # fmt: skip
        out.append(line([(x + 1.55 * s, base - y * s), (x + 2.0 * s, base - y * s)], kit.CREAM, 1))
        out.append(text(x + 2.1 * s, base - y * s + 4, words, 13, anchor="start"))
    out.append(line([(x - 14, base), (x - 14, base - 7 * s)], kit.CREAM, 1))
    out.append(text(x - 20, base - 3.5 * s, "7", 15, anchor="end"))
    # Stripes in plan, and the wall band in side view.
    x = 1370
    out.append(text(x, top + 24, "Stripes and band", 20, anchor="start"))
    out.append(rect(x, top + 42, 180, 80, kit.SURFACES["vct"]["clean"]))
    for at in (2, 16):
        out.append(rect(x + at * 9, top + 42, 9, 80, kit.TEAL))
    out.append(text(x + 90, top + 87, "hall 20 wide", 13, kit.INK))
    out.append(text(x, top + 140, "Two floor stripes, 1 wide,", 13, anchor="start"))
    out.append(text(x, top + 157, "from 7 to 8 each side of centre", 13, anchor="start"))
    out.append(rect(x, top + 170, 180, 84, kit.SURFACES["wall"]["clean"]))
    out.append(rect(x, top + 254 - 5.5 * 6, 180, 2 * 6, kit.TEAL))
    out.append(rect(x, top + 254 - 0.5 * 6, 180, 0.5 * 6, kit.RUBBER))
    out.append(text(x, top + 272, "Teal band 3.5 to 5.5 high,", 13, anchor="start"))
    out.append(text(x, top + 289, "rubber base trim 0.5 high", 13, anchor="start"))
    return "".join(out)


def board():
    out = [rect(0, 0, 1600, 2300, (34, 40, 44))]
    out.append(rect(0, 0, 1600, 128, kit.TEAL))
    out.append(rect(0, 128, 1600, 6, kit.GOLD))
    out.append(heron(32, 10, 110, kit.CREAM))
    out.append(text(170, 62, kit.SCHOOL_NAME, 42, kit.CREAM, "start", 'font-weight="bold"'))
    out.append(text(170, 100, "Home of the %s. Worn-down school style kit. Draft for approval." % kit.MASCOT, 20, kit.CREAM, "start"))
    chips = (("Teal", kit.TEAL), ("Gold", kit.GOLD), ("Cream", kit.CREAM), ("Ink", kit.INK), ("Worn plate", kit.WORN_PLATE), ("Stain", kit.STAIN))
    for i, (name, colour) in enumerate(chips):
        x = 1010 + i * 96
        out.append(rect(x, 24, 80, 58, colour, 'stroke="#eee8d6" stroke-width="2"'))
        out.append(text(x + 40, 104, name, 14))
    for row, (title, view, signs) in enumerate(VIEWS):
        top = 144 + row * 460
        for column, worn in enumerate((False, True)):
            x, y = 40 + column * 780, top + 34
            room = view(worn)
            name = "view%d%d" % (row, column)
            out.append(text(x, top + 25, "%s, %s" % (title, "a little worn" if worn else "clean"), 20, anchor="start"))
            out.append('<clipPath id="%s"><rect x="0" y="0" width="%d" height="%d"/></clipPath>' % (name, PANEL_W, PANEL_H))
            out.append('<g transform="translate(%d %d)"><g clip-path="url(#%s)">%s</g></g>' % (x, y, name, "".join(room.parts)))
        legend = "     ".join("%d  %s" % (i, sign) for i, sign in enumerate(signs, 1))
        out.append(text(1560, top + 25, legend, 16, kit.GOLD, "end", 'xml:space="preserve"'))
    out.append(footer(1988))
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 2300" width="1600" height="2300">'
        + "".join(out)
        + "</svg>\n"
    )


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    drawn = board()
    if arguments:
        if not OUT.is_file() or OUT.read_text(encoding="utf-8") != drawn:
            print("FAIL: %s is stale: run python3 tools/kit/draw_board.py" % OUT.name, file=sys.stderr)
            return 1
        print("The look board is up to date.")
        return 0
    OUT.write_text(drawn, encoding="utf-8")
    print("Wrote %s" % OUT.relative_to(kit.ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
