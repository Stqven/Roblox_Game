#!/usr/bin/env python3
"""Writes the kit's seamless textures and decal sheet into kit/textures, from fixed seeds.

Usage: python3 tools/kit/build_textures.py          check, then write the PNGs
       python3 tools/kit/build_textures.py --check  check, and fail if the committed PNGs differ

--check compares the decoded pixels, because zlib versions can compress differently.
"""

import math
import random
import sys

sys.dont_write_bytecode = True

import kit  # noqa: E402

SIZE = 512
ROUGH_SIZE = 64
SHEET = 1024
CLEAR = 16  # pixels left empty around each decal


def noise(seed, cells, size=SIZE):
    """Smooth noise from -1 to 1 that wraps at the edges, as a list of size * size values."""
    rng = random.Random(seed)
    lattice = [[rng.uniform(-1, 1) for _ in range(cells)] for _ in range(cells)]
    steps = []
    for p in range(size):
        at = p * cells / size
        i = int(at)
        t = at - i
        steps.append((i, (i + 1) % cells, t * t * (3 - 2 * t)))
    values = []
    for j, k, v in steps:
        row = [a + (b - a) * v for a, b in zip(lattice[j], lattice[k])]
        values.extend(row[i] + (row[n] - row[i]) * u for i, n, u in steps)
    return values


class Canvas:
    """An RGB image whose drawing wraps at the edges, so that it tiles."""

    def __init__(self, colour, seed):
        self.pixels = [list(colour) for _ in range(SIZE * SIZE)]
        self.rng = random.Random(seed)

    def blend(self, x, y, colour, alpha):
        pixel = self.pixels[(y % SIZE) * SIZE + (x % SIZE)]
        for c in range(3):
            pixel[c] += (colour[c] - pixel[c]) * alpha

    def mottle(self, seed, cells, amount):
        for pixel, value in zip(self.pixels, noise(seed, cells)):
            shift = value * amount
            pixel[0] += shift
            pixel[1] += shift
            pixel[2] += shift

    def rect(self, x0, y0, x1, y1, colour, alpha=1.0):
        for y in range(y0, y1):
            for x in range(x0, x1):
                self.blend(x, y, colour, alpha)

    def dot(self, x, y, radius, colour, alpha):
        for j in range(int(y - radius - 1), int(y + radius + 2)):
            for i in range(int(x - radius - 1), int(x + radius + 2)):
                cover = radius + 0.5 - math.hypot(i - x, j - y)
                if cover > 0:
                    self.blend(i, j, colour, alpha * min(cover, 1))

    def stroke(self, points, width, colour, alpha):
        """A line through the points, tapering to nothing at both ends."""
        samples = []
        for (ax, ay), (bx, by) in zip(points, points[1:]):
            count = max(int(math.hypot(bx - ax, by - ay) * 1.5), 1)
            samples.extend(
                (ax + (bx - ax) * i / count, ay + (by - ay) * i / count) for i in range(count)
            )
        cover = {}
        for n, (x, y) in enumerate(samples):
            radius = width / 2 * (0.35 + 0.65 * math.sin(math.pi * (n + 0.5) / len(samples)))
            for j in range(int(y - radius - 1), int(y + radius + 2)):
                for i in range(int(x - radius - 1), int(x + radius + 2)):
                    value = min(radius + 0.5 - math.hypot(i - x, j - y), 1)
                    if value > cover.get((i, j), 0):
                        cover[(i, j)] = value
        for (i, j), value in cover.items():
            self.blend(i, j, colour, alpha * value)

    def scratches(self, count, colour, lengths, width, alpha, angle=None):
        rng = self.rng
        for _ in range(count):
            x, y = rng.uniform(0, SIZE), rng.uniform(0, SIZE)
            a = rng.uniform(0, math.tau) if angle is None else angle + rng.uniform(-0.25, 0.25)
            length = rng.uniform(*lengths)
            bend = rng.uniform(-0.15, 0.15) * length
            middle = (
                x + math.cos(a) * length / 2 - math.sin(a) * bend,
                y + math.sin(a) * length / 2 + math.cos(a) * bend,
            )
            end = (x + math.cos(a) * length, y + math.sin(a) * length)
            self.stroke([(x, y), middle, end], width, colour, alpha)

    def speckle(self, count, colours, radius, alpha):
        rng = self.rng
        for _ in range(count):
            x, y = rng.uniform(0, SIZE), rng.uniform(0, SIZE)
            self.dot(x, y, rng.uniform(radius * 0.6, radius), rng.choice(colours), alpha)

    def patches(self, count, radius, colour, alpha):
        """Soft round patches, such as dull or faded places."""
        rng = self.rng
        for _ in range(count):
            x, y = rng.randrange(SIZE), rng.randrange(SIZE)
            r = int(rng.uniform(radius * 0.6, radius))
            squash = rng.uniform(0.5, 1)
            for j in range(-r, r + 1):
                for i in range(-r, r + 1):
                    fade = 1 - math.hypot(i, j / squash) / r
                    if fade > 0:
                        self.blend(x + i, y + j, colour, alpha * min(fade * 2, 1))

    def grid(self, step, width, colour, alpha=1.0):
        """Joints between tiles. The image's own edge is a joint, split between both sides."""
        half = width // 2
        for at in range(0, SIZE, step):
            self.rect(0, at - half, SIZE, at - half + width, colour, alpha)
            for start in range(0, SIZE, step):
                self.rect(at - half, start - half + width, at - half + width, start + step - half, colour, alpha)  # fmt: skip

    def tones(self, step, amount):
        """Each tile a touch lighter or darker than the next."""
        for y in range(0, SIZE, step):
            for x in range(0, SIZE, step):
                shift = self.rng.uniform(-amount, amount)
                for j in range(y, y + step):
                    for i in range(x, x + step):
                        pixel = self.pixels[j * SIZE + i]
                        pixel[0] += shift
                        pixel[1] += shift
                        pixel[2] += shift

    def bytes(self):
        return bytes(min(255, max(0, int(c + 0.5))) for pixel in self.pixels for c in pixel)


def shade(colour, factor):
    return tuple(min(255, c * factor) for c in colour)


def vct(worn):
    colour = kit.SURFACES["vct"]["worn" if worn else "clean"]
    canvas = Canvas(colour, 100 + worn)
    canvas.tones(128, 4)
    canvas.mottle(1, 32, 4)
    canvas.speckle(2600, [shade(colour, 0.78), shade(colour, 0.88), shade(colour, 1.22)], 2.2, 0.8)
    if worn:
        canvas.patches(9, 80, (128, 126, 116), 0.28)
        canvas.scratches(70, (206, 202, 190), (18, 60), 3.5, 0.55)
        canvas.scratches(120, (212, 209, 198), (6, 22), 1.6, 0.5)
    canvas.grid(128, 2, shade(colour, 0.72), 0.8)
    return canvas


def wall(worn):
    """Near white: the part's colour tints it."""
    canvas = Canvas((kit.TINT_BASE["wall"],) * 3, 200 + worn)
    canvas.mottle(2, 6, 3)
    canvas.mottle(3, 96, 3)
    if worn:
        canvas.patches(6, 90, (228, 228, 228), 0.5)
        rng = canvas.rng
        for _ in range(5):
            x, y = rng.uniform(0, SIZE), rng.uniform(0, SIZE)
            points = [(x, y)]
            for _ in range(9):
                x += rng.uniform(-11, 11)
                y += rng.uniform(6, 20)
                points.append((x, y))
            canvas.stroke(points, 2.2, (156, 156, 156), 0.85)
            canvas.stroke([points[4], (points[4][0] + 22, points[4][1] + 14)], 1.4, (170, 170, 170), 0.8)
    return canvas


def ceiling(worn):
    colour = kit.SURFACES["ceiling"]["worn" if worn else "clean"]
    canvas = Canvas(colour, 300 + worn)
    canvas.mottle(4, 64, 4)
    canvas.speckle(3200, [shade(colour, 0.82), shade(colour, 0.9)], 1.7, 0.75)
    if worn:
        canvas.patches(5, 46, kit.STAIN, 0.4)
        canvas.scratches(14, shade(colour, 0.86), (8, 30), 2, 0.6)
    canvas.grid(256, 4, shade(colour, 0.76))
    return canvas


def gymwood(worn):
    colour = kit.SURFACES["gymwood"]["worn" if worn else "clean"]
    canvas = Canvas(colour, 400 + worn)
    rng = canvas.rng
    board = SIZE // 16
    for b in range(16):
        start = rng.randrange(SIZE)
        ends = [start, start + rng.randrange(150, 360), start + SIZE]
        for y0, y1 in zip(ends, ends[1:]):
            canvas.rect(b * board, y0, (b + 1) * board, y1, shade(colour, rng.uniform(0.9, 1.1)))
            canvas.rect(b * board, y0, (b + 1) * board, y0 + 2, shade(colour, 0.7), 0.8)
        for _ in range(9):
            x = b * board + rng.uniform(4, board - 4)
            y = rng.uniform(0, SIZE)
            canvas.stroke([(x, y), (x + rng.uniform(-2, 2), y + 40), (x, y + 80)], 1.4, shade(colour, 0.84), 0.6)
        canvas.rect(b * board, 0, b * board + 1, SIZE, shade(colour, 0.66), 0.85)
    if worn:
        canvas.patches(7, 70, (184, 160, 126), 0.25)
        canvas.scratches(90, (228, 206, 170), (20, 90), 1.8, 0.65, angle=0.5)
        canvas.scratches(60, (232, 212, 178), (8, 30), 1.4, 0.6)
    return canvas


def cafetile(worn):
    colour = kit.SURFACES["cafetile"]["worn" if worn else "clean"]
    canvas = Canvas(colour, 500 + worn)
    canvas.tones(64, 6 if worn else 3)
    canvas.mottle(5, 24, 3)
    if worn:
        canvas.scratches(30, shade(colour, 1.14), (8, 36), 1.8, 0.7)
        canvas.patches(6, 70, (178, 178, 166), 0.25)
    canvas.grid(64, 4, (150, 150, 140) if worn else (186, 188, 180))
    return canvas


def locker(worn):
    """Light grey: the part's colour tints it. Scratches are lighter than the paint."""
    base = kit.TINT_BASE["locker"]
    canvas = Canvas((base,) * 3, 600 + worn)
    # Faint brushed paint, running down.
    rng = random.Random(61)
    streaks = [rng.uniform(-3, 3) for _ in range(SIZE)]
    for index, pixel in enumerate(canvas.pixels):
        for c in range(3):
            pixel[c] += streaks[index % SIZE]
    canvas.mottle(6, 12, 3)
    if worn:
        canvas.patches(10, 60, (base - 20,) * 3, 0.6)
        canvas.scratches(46, (255, 255, 255), (16, 90), 2.4, 0.9, angle=1.2)
        canvas.scratches(60, (255, 255, 255), (6, 26), 1.6, 0.8)
    return canvas


PAINTERS = {
    "vct": vct,
    "wall": wall,
    "ceiling": ceiling,
    "gymwood": gymwood,
    "cafetile": cafetile,
    "locker": locker,
}


# ---------------------------------------------------------------------------
# The decal sheet: four 512 squares on a transparent ground.


def inside(x, y, shape):
    hit = False
    for (ax, ay), (bx, by) in zip(shape, shape[1:] + shape[:1]):
        if (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay):
            hit = not hit
    return hit


def heron_alpha(x, y, shapes, boxes):
    hits = 0
    for dx in (0.25, 0.75):
        for dy in (0.25, 0.75):
            px, py = x + dx, y + dy
            hits += any(
                b[0] <= px <= b[1] and b[2] <= py <= b[3] and inside(px, py, shape)
                for shape, b in zip(shapes, boxes)
            )
    return hits / 4


def decal_sheet():
    """RGBA bytes. Clear pixels keep their quarter's colour, so that edges don't darken."""
    half = SHEET // 2
    colours = {"stain": kit.STAIN, "crack": (112, 108, 98), "scuff": (214, 210, 198), "heron": kit.TEAL}
    sheet = bytearray(SHEET * SHEET * 4)

    def put(name, x, y, colour, alpha):
        column, row = kit.DECALS[name]
        at = ((row * half + y) * SHEET + column * half + x) * 4
        sheet[at : at + 4] = bytes((*(int(c + 0.5) for c in colour), int(alpha * 255 + 0.5)))

    for name, colour in colours.items():
        column, row = kit.DECALS[name]
        line = bytes((*colour, 0)) * half
        for y in range(half):
            at = ((row * half + y) * SHEET + column * half) * 4
            sheet[at : at + half * 4] = line

    # Stain: a ragged pale tea blot with a slightly darker tide mark.
    wobble, grain = noise(71, 9), noise(72, 40)
    for y in range(half):
        for x in range(half):
            d = math.hypot(x - 256, (y - 256) * 1.15) / 200 + wobble[y * half + x] * 0.22
            if d >= 1:
                continue
            tide = max(0.0, 1 - abs(d - 0.86) / 0.1)
            mix = min(1.0, tide + max(grain[y * half + x], 0) * 0.3)
            tone = tuple(a + (b - a) * mix for a, b in zip(kit.STAIN, kit.STAIN_DARKEST))
            alpha = min((1 - d) / 0.05, 1) * (0.72 + 0.23 * tide)
            put("stain", x, y, tone, alpha)

    # Crack and scuffs are drawn on a wrapping canvas, well inside the clear border.
    crack = Canvas((0, 0, 0), 81)
    rng = crack.rng
    x, y = 250, 40.0
    trunk = [(x, y)]
    while y < 440:
        x = min(360, max(150, x + rng.uniform(-30, 30)))
        y += rng.uniform(18, 40)
        trunk.append((x, y))
    crack.stroke(trunk, 7, (255, 255, 255), 1)
    for index, way in ((3, 1), (6, -1), (9, 1)):
        bx, by = trunk[index % len(trunk)]
        branch = [(bx, by)]
        for _ in range(4):
            bx += way * rng.uniform(12, 30)
            by += rng.uniform(4, 26)
            branch.append((bx, by))
        crack.stroke(branch, 4, (255, 255, 255), 1)

    scuff = Canvas((0, 0, 0), 82)
    rng = scuff.rng
    for _ in range(26):
        x, y = rng.uniform(90, 330), rng.uniform(100, 400)
        dx, bend = rng.uniform(40, 130), rng.uniform(-40, 40)
        curve = kit.bezier((x, y), (x + dx * 0.3, y + bend), (x + dx * 0.7, y + bend), (x + dx, y + bend * 0.3), 12)  # fmt: skip
        scuff.stroke(curve, rng.uniform(4, 10), (255, 255, 255), rng.uniform(0.45, 0.85))

    for name, canvas in (("crack", crack), ("scuff", scuff)):
        for y in range(CLEAR, half - CLEAR):
            for x in range(CLEAR, half - CLEAR):
                value = canvas.pixels[y * SIZE + x][0]
                if value > 0.5:
                    put(name, x, y, colours[name], min(value / 255, 1))

    scale = (half - 2 * 40) / 100
    shapes = [[(40 + px * scale, 40 + py * scale) for px, py in shape] for shape in kit.heron()]
    boxes = [
        (min(p[0] for p in s), max(p[0] for p in s), min(p[1] for p in s), max(p[1] for p in s))
        for s in shapes
    ]
    for y in range(CLEAR, half - CLEAR):
        for x in range(CLEAR, half - CLEAR):
            alpha = heron_alpha(x, y, shapes, boxes)
            if alpha:
                put("heron", x, y, kit.TEAL, alpha)
    return bytes(sheet)


# ---------------------------------------------------------------------------


def images():
    """Image name to (width, height, channels, pixels)."""
    out = {}
    for name in kit.COLOUR_IMAGES:
        surface, finish = name.rsplit("_", 1)
        out[name] = (SIZE, SIZE, 3, PAINTERS[surface](finish == "worn").bytes())
    for name, value in kit.ROUGHNESS.items():
        out[name] = (ROUGH_SIZE, ROUGH_SIZE, 1, bytes([value]) * ROUGH_SIZE**2)
    out["decals"] = (SHEET, SHEET, 4, decal_sheet())
    return out


def seam_step(width, height, channels, pixels):
    """How much bigger the jump across the wrap is than the biggest jump inside the image."""

    def column(x):
        return sum(pixels[(y * width + x) * channels] for y in range(height)) / height

    def row(y):
        return sum(pixels[y * width * channels : (y + 1) * width * channels : channels]) / width

    worst = 0.0
    for line, count in ((column, width), (row, height)):
        values = [line(i) for i in range(count)]
        inner = max(abs(a - b) for a, b in zip(values, values[1:]))
        worst = max(worst, abs(values[-1] - values[0]) - inner)
    return worst


def check(made):
    failures = []
    if sorted(made) != sorted(kit.IMAGES):
        failures.append("the images made are not the ones in kit.IMAGES")
    for name in kit.COLOUR_IMAGES:
        if seam_step(*made[name]) > 1:
            failures.append("%s has a seam where it repeats" % name)
    # No wear may look like blood: nothing in any image is much redder than it is green, apart
    # from the gym's wood, which is a light tan.
    for name, (_, _, channels, pixels) in made.items():
        if channels < 3 or name.startswith("gymwood"):
            continue
        if any(
            r - g > 30 and (channels == 3 or a > 0)
            for r, g, a in zip(pixels[0::channels], pixels[1::channels], pixels[channels - 1 :: channels])
        ):
            failures.append("%s has a reddish pixel" % name)
    half = SHEET // 2
    column, row = kit.DECALS["stain"]
    sheet = made["decals"][3]
    for y in range(row * half, (row + 1) * half):
        for x in range(column * half, (column + 1) * half):
            at = (y * SHEET + x) * 4
            if sheet[at + 3] and not all(
                low <= sheet[at + c] <= high
                for c, (low, high) in enumerate(zip(kit.STAIN_DARKEST, kit.STAIN))
            ):
                return failures + ["the stain decal leaves the stain colour range"]
    for name, (column, row) in kit.DECALS.items():
        for y in range(half):
            for x in range(half):
                border = min(x, y, half - 1 - x, half - 1 - y) < CLEAR
                if border and sheet[((row * half + y) * SHEET + column * half + x) * 4 + 3]:
                    return failures + ["the %s decal is within %d px of its edge" % (name, CLEAR)]
    return failures


def main(arguments):
    if arguments not in ([], ["--check"]):
        raise SystemExit(__doc__)
    checking = bool(arguments)
    made = images()
    failures = check(made)
    expected = {kit.TEXTURE_DIR / (name + ".png"): image for name, image in made.items()}
    if kit.TEXTURE_DIR.is_dir():
        for path in sorted(kit.TEXTURE_DIR.iterdir()):
            if path not in expected and path.name != ".DS_Store":
                failures.append("%s was not generated by this script" % path.relative_to(kit.ROOT))
    if checking:
        for path, image in expected.items():
            try:
                same = kit.png_pixels(path.read_bytes()) == image
            except (OSError, ValueError, KeyError):
                same = False
            if not same:
                failures.append("%s is stale: run python3 tools/kit/build_textures.py" % path.name)
    if failures:
        for failure in failures:
            print("FAIL: %s" % failure, file=sys.stderr)
        return 1
    if not checking:
        kit.TEXTURE_DIR.mkdir(parents=True, exist_ok=True)
        for path, image in expected.items():
            path.write_bytes(kit.png_bytes(*image))
    print("All %d textures pass%s." % (len(made), "" if checking else ". Wrote them"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
