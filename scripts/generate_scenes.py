#!/usr/bin/env python3
"""Generate GlyphWall's ten original, seamless terminal-art scenes (stdlib only).

Examples: python3 scripts/generate_scenes.py --list
          python3 scripts/generate_scenes.py --preview tidepool --frame 16
          python3 scripts/generate_scenes.py --check
SPDX-License-Identifier: MIT
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

C, R, N, FPS = 96, 32, 80, 10
TAU = math.tau
DEFAULT_DIR = Path(__file__).resolve().parents[1] / "Sources/GlyphWall/Resources/Scenes"


def pixel(v):
    # Stable ties even on systems whose last libm bit differs.
    return math.floor(round(v, 7) + .5)


def oscill(t):
    return math.sin(TAU * t)


def noise(n, salt):
    """Integer mixer; no mutable PRNG or randomized hash(), including between runs."""
    n = (n + 0x9E3779B9 * (1 + salt)) & 0xFFFFFFFF
    n = ((n ^ (n >> 16)) * 0x7FEB352D) & 0xFFFFFFFF
    n = ((n ^ (n >> 15)) * 0x846CA68B) & 0xFFFFFFFF
    return (n ^ (n >> 16)) / 4294967296


class Frame:
    def __init__(self):
        self.rows = [[" "] * C for _ in range(R)]

    def put(self, x, y, glyph):
        x, y = pixel(x), pixel(y)
        if 0 <= x < C and 0 <= y < R:
            self.rows[y][x] = glyph

    def write(self, x, y, text):
        for k, glyph in enumerate(text):
            self.put(x + k, y, glyph)

    def line(self, a, b, glyph=None, dotted=False):
        x, y = a
        dx, dy = b[0] - x, b[1] - y
        steps = max(1, math.ceil(round(max(abs(dx), abs(dy)), 7)))
        if not glyph:
            glyph = "_" if abs(dx) > 3.4 * abs(dy) else "|" if abs(dy) > 1.8 * abs(dx) else "\\" if dx * dy > 0 else "/"
        for k in range(steps + 1):
            if not (dotted and k % 3 == 1):
                u = k / steps
                self.put(x + dx * u, y + dy * u, glyph)

    def finish(self):
        return "\n".join("".join(row) for row in self.rows)


def glints(f, count, seed, t, ymax=R):
    for i in range(count):
        v = oscill(t + noise(i, seed + 2))
        f.put(noise(i, seed) * (C - 1), noise(i, seed + 1) * (ymax - 1),
              "+" if v > .965 else "." if v > -.45 else " ")


def downpour(f, t):
    for i in range(51):
        depth = noise(i, 1)
        p = (noise(i, 2) + (1 + (i % 3)) * t) % 1
        end = 22 + noise(i, 4) * 9
        y = -5 + p * (end + 5)
        x = noise(i, 3) * (C + 13) - 6 - 4.5 * p
        if p < .86:
            f.put(x, y, "/" if depth > .56 else ":")
            if depth > .38:
                f.put(x + .45, y - 1, "'" if depth > .62 else ".")
            if depth > .85:
                f.put(x + 1, y - 2, ".")
        else:
            life = (p - .86) / .14
            radius = .6 + life * (2 + 3 * depth)
            for s in (-1, 1):
                f.put(x + s * radius, end, "(" if s < 0 and life < .6 else ")" if s > 0 and life < .6 else ".")
            if life < .6:
                f.put(x, end - .4, "_")


def tidepool(f, t):
    glints(f, 17, 11, t, 7)
    for k in range(6):
        for x in range(C):
            u = x / C
            y = (9.5 + 3.5 * k + (1.3 + .24 * k) * oscill(1.13 * u + .08 * k - t)
                 + 1.16 * oscill(2.4 * u - .14 * k + t) + .48 * oscill(3.2 * u + t))
            slope = (1.1 + .21 * k) * math.cos(TAU * (1.13 * u + .08 * k - t)) + 1.8 * math.cos(TAU * (2.4 * u - .14 * k + t))
            f.put(x, y, ("." if k == 0 else "~") if abs(slope) < 1.1 else "_" if abs(slope) < 1.8 else "/" if slope < 0 else "\\")
            if k in (3, 5) and (x + 3 * k) % 6 < 2:
                f.put(x, y + 1.35, ".")


def orbitarium(f, t):
    glints(f, 24, 21, t)
    cx, cy = 47.5, 15.5
    def orbit(rad, tilt, a):
        # Ellipses rotated in physical (square) space, not in text cells.
        x, y = rad * math.cos(a), rad * .32 * math.sin(a)
        return cx + x * math.cos(tilt) - y * math.sin(tilt), cy + (x * math.sin(tilt) + y * math.cos(tilt)) * .50
    for j, (rad, tilt) in enumerate(((15, -.5), (29, .6), (43, -.31))):
        for k in range(130):
            if (k + j) % 3:
                f.put(*orbit(rad, tilt, TAU * k / 130), "." if j != 1 else ":")
    for x in range(41, 55):
        for y in range(12, 20):
            r = ((x - cx) / 5.3) ** 2 + ((y - cy) / 2.8) ** 2
            if r < 1:
                f.put(x, y, "@" if r < .24 else "O" if x < cx else "+")
    for j, (rad, tilt, speed) in enumerate(((15, -.5, 3), (29, .6, -2), (43, -.31, 1))):
        a = (t * speed + .23 * j) * TAU
        for trail in range(6, 0, -1):
            f.put(*orbit(rad, tilt, a - (1 if speed > 0 else -1) * trail * .032), "." if trail > 3 else ":")
        x, y = orbit(rad, tilt, a)
        if j == 2:
            f.put(x - 1, y, "(")
            f.put(x + 1, y, ")")
        f.put(x, y, "*O@"[j])


def outbound(f, t):
    cx, cy = 55.0, 15.0
    for i in range(100):
        z = (noise(i, 31) + t * (1 + (i % 5 == 0))) % 1
        if z < .10:
            continue
        a = noise(i, 32) * TAU
        r = 2.2 + 77 * z * z
        dx, dy = math.cos(a), .48 * math.sin(a)
        x, y = cx + r * dx, cy + r * dy
        if z > .60:
            tail = (z - .5) ** 2 * 37
            f.line((x - dx * tail, y - dy * tail), (x, y), ".")
        f.put(x, y, "." if z < .42 else "+" if z < .77 else "*")


def nightline(f, t):
    glints(f, 25, 41, t, 10)
    for i, row in enumerate((" .--.", "(   ", " '--'")):
        f.write(73, 2 + i, row)
    # Back row: dotted rooftops. Foreground: silhouette with sparse warm windows.
    for layer in (0, 1):
        left, k = -2, 0
        while left < C:
            w = 3 + int(7 * noise(k, 43 + layer))
            top = int(9 + 10 * noise(k, 45 + layer)) + 4 * layer
            right = min(C, left + w)
            for x in range(max(0, left), right):
                f.put(x, top, "." if layer == 0 else "_")
                for y in range(top + 1, 25):
                    lit = noise(x // 2 + 100 * (y // 2), 47 + layer)
                    if layer and (x == left or x == right - 1):
                        glyph = "|"
                    elif (x - left) % 3 == 1 and (y - top) % 3 == 1 and lit > .24:
                        glyph = ":" if not layer else "+" if oscill(t + lit * 7) > .3 else ":"
                    else:
                        glyph = " "
                    f.put(x, y, glyph)
            left += w + 1
            k += 1
    for x in range(C):
        f.put(x, 26, "=")
        if x % 14 < 2:
            f.put(x, 27, "|")
            f.put(x, 28, "'")
    # Off-screen margin makes the tram disappear before its periodic wrap.
    x = -24 + t * (C + 26)
    f.write(x, 23, " .-----..-----..---.")
    f.write(x, 24, "[+|+|+][+|+|+][+|+|>")
    f.write(x, 25, " 'o--o' 'o--o' 'o-o'")


def sungrid(f, t):
    cx, h = 47.5, 16
    glints(f, 36, 55, t, 14)
    sunx = cx + 3.8 * oscill(t)
    suny = 9.5 + 1.35 * oscill(t + .2)
    for y in range(0, 16):
        for x in range(25, 71):
            s = ((x - sunx) / 15.0) ** 2 + ((y - suny) / 7.30) ** 2
            if s <= 1 and (y <= 8 or y % 3):
                f.put(x, y, "-" if y % 3 == 0 else "=" if s < .94 else ".")
    for x in range(C):
        v = abs((x - cx) / 48)
        y = 16 - v * (2.0 + 1.7 * oscill(.069 * x) + .8 * oscill(.14 * x))
        f.put(x, y, ".")
        f.put(x, h, "_")
    for slope in (-10, -5, -2.7, -1.3, -.48, .48, 1.3, 2.7, 5, 10):
        f.line((cx + slope, h + 1), (cx + 16 * slope, h + 16), ".")
    for i in range(9):
        z = (i / 9 + t) % 1
        y = h + .8 + 17 * z ** 2.7
        for x in range(C):
            if z > .5 or x % 4:
                f.put(x, y, "-" if z > .60 else ".")


def auroral(f, t):
    glints(f, 36, 61, t, 24)
    for x in range(C):
        u = x / C
        envelope = .70 + .30 * oscill(.9 * u + t)
        crest = 7.5 + 3.2 * oscill(1.28 * u - t) + 2.0 * oscill(2.45 * u + t)
        crest2 = 14.5 + 3.7 * oscill(1.13 * u + t + .2)
        for y in range(R):
            d, d2 = y - crest, y - crest2
            strands = .56 + .44 * (.5 + .5 * oscill(13.4 * u + .25 * oscill(t) + .035 * y)) ** 2
            v = envelope * strands * (math.exp(-(d / (1.65 if d > 0 else 4.25)) ** 2) +
                                        .61 * math.exp(-(d2 / (1.6 if d2 > 0 else 3.4)) ** 2))
            if v > .15:
                ramp = ".,:;=+*"
                f.put(x, y, ramp[min(6, int((v - .15) * 7.3))])
    for x in range(C):
        ridge = 28.5 + 1.1 * oscill(2.1 * x / C) + .75 * oscill(4.5 * x / C)
        f.put(x, ridge, "." if x % 3 else "'")


def pelagia(f, t):
    for i in range(30):
        x = noise(i, 71) * (C + 5) + oscill(t + noise(i, 72)) * 1.5
        y = ((noise(i, 73) - t) % 1) * (R + 6) - 3
        f.put(x, y, "o" if i % 9 == 0 else ".")
    cx = 47 + 6.8 * oscill(t)
    cy = 9.2 + 1.15 * oscill(t * 2 + .12)
    rad = 13.2 + 1.55 * oscill(2 * t)
    for dx in range(-16, 17):
        u = dx / rad
        if abs(u) >= 1:
            continue
        top = cy - 5.5 * math.sqrt(1 - u * u)
        bottom = cy + .50 * oscill(2.7 * u + 2 * t)
        f.put(cx + dx, top, "_" if abs(u) < .45 else "/" if u < 0 else "\\")
        for y in range(math.ceil(top) + 1, math.floor(bottom)):
            if (dx + 16) % 4 == 0:
                f.put(cx + dx, y, ":")
            elif (dx + 3 * y) % 8 == 3:
                f.put(cx + dx, y, ".")
        f.put(cx + dx, bottom, "~")
    for k in range(9):
        anchor = (k - 4) * rad / 4.7
        length = 11 + 5 * (1 - abs(k - 4) / 4) + (k % 3)
        previous = (cx + anchor, cy + 1)
        for j in range(1, int(length) + 1):
            u = j / length
            x = cx + anchor + u * (1.3 * oscill(2.8 * u + t + k * .13) + 4.4 * oscill(1.05 * u - t + k * .035))
            p = (x, cy + j + 1)
            f.line(previous, p, "." if u > .81 else ":" if k % 2 else None)
            previous = p


def contours(f, t):
    # Three moving summits; equal-height levels, gently warped by two fields.
    summits = []
    for x, y, phase, gain, w, h in ((.26, .40, .1, 1.1, .19, .23), (.65, .49, .43, .95, .22, .25), (.82, .18, .77, .70, .12, .14)):
        summits.append((x + .055 * oscill(t + phase), y + .09 * oscill(t - phase), gain, w, h))
    for y in range(R):
        for x in range(C):
            u, v = x / C, y / R
            a = u + .028 * oscill(v * 1.65 + t) + .016 * oscill(u * 3.2 - t)
            b = v + .035 * oscill(u * 2.6 - t)
            height = sum(g * math.exp(-((a - xx) / w) ** 2 - ((b - yy) / h) ** 2) for xx, yy, g, w, h in summits)
            level = height * 8
            rung = pixel(level)
            if rung > 0 and abs(level - rung) <= .146 + .014 * rung:
                f.put(x, y, ".:+*#"[min(4, rung // 2)])
    for x in range(6, C - 2, 14):
        f.put(x, R - 3, "+" if x % 2 else "|")
        if x < C - 15:
            for j in range(3, 13, 3):
                f.put(x + j, R - 3, ".")


def facet(f, t):
    # A skewed, slowly pirouetting eight-sided crystal in a drafting frame.
    for x, y, dx, dy in ((15, 3, 1, 1), (80, 3, -1, 1), (15, 28, 1, -1), (80, 28, -1, -1)):
        f.put(x, y, "+")
        for i in range(1, 5):
            f.put(x + i * dx, y, "-")
        f.put(x, y + dy, "|")
    a = TAU * t
    beta = .34 + .14 * oscill(t)
    pts = []
    for x, y, z in ((0, -1.16, .08), (1.06, .02, 0), (.04, -.11, .96), (-.94, .08, .04), (0, .04, -1), (.05, 1.08, 0)):
        xx, zz = x * math.cos(a) + z * math.sin(a), z * math.cos(a) - x * math.sin(a)
        yy, depth = y * math.cos(beta) - zz * math.sin(beta), y * math.sin(beta) + zz * math.cos(beta)
        pts.append((47.5 + 24 * xx + 2.9 * yy, 15.5 + 10.1 * yy - 1.4 * xx, depth))
    pairs = [(j, 1 + j % 4) for j in range(1, 5)]
    pairs.extend((end, j) for end in (0, 5) for j in range(1, 5))
    for i, j in sorted(pairs, key=lambda e: pts[e[0]][2] + pts[e[1]][2]):
        front = pts[i][2] + pts[j][2] > -.04
        f.line(pts[i][:2], pts[j][:2], None if front else ".", not front)
    for x, y, z in pts:
        f.put(x, y, "+" if z >= 0 else ":")


@dataclass(frozen=True)
class Scene:
    key: str
    title: str
    subtitle: str
    palette: tuple[str, str, str, str]
    draw: Callable[[Frame, float], None]

    def render(self, index):
        frame = Frame()
        self.draw(frame, (index % N) / N)
        return frame.finish()

    def payload(self):
        return {"id": self.key, "title": self.title, "subtitle": self.subtitle,
                "palette": self.palette, "cols": C, "rows": R, "fps": FPS,
                "frames": [self.render(i) for i in range(N)]}

    def encoded(self):
        return (json.dumps(self.payload(), ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")


SCENES = (
    Scene("rain-glass", "Rain Glass", "Дождевые штрихи и круги на мокром асфальте.", ("#0C1118", "#577087", "#8FB9D0", "#D5EBF1"), downpour),
    Scene("tidepool", "Tidepool", "Шесть бирюзовых волн дышат в противофазе.", ("#081414", "#327A77", "#6BB7A8", "#C7EBCA"), tidepool),
    Scene("orbitarium", "Orbitarium", "Три спутника прочерчивают орбиты вокруг янтарной звезды.", ("#15100D", "#85634B", "#D49B5C", "#FAE5B9"), orbitarium),
    Scene("outbound", "Outbound", "Разлёт звёзд из одной тихой точки.", ("#0B0B1A", "#65638D", "#ABA4E2", "#EFEAFF"), outbound),
    Scene("nightline", "Nightline", "Последний трамвай проходит вдоль светящихся окон.", ("#101320", "#646B85", "#AF8F94", "#F5CAA8"), nightline),
    Scene("sungrid", "Sungrid", "Полосатое солнце над сеткой ночного шоссе.", ("#180E20", "#84578C", "#DE84AB", "#F6D6B0"), sungrid),
    Scene("auroral-veil", "Auroral Veil", "Две ленты полярного сияния над неподвижным хребтом.", ("#071715", "#2B7468", "#6BCAA2", "#C9EEC0"), auroral),
    Scene("pelagia", "Pelagia", "Медуза пульсирует в спокойной толще воды.", ("#09151F", "#44718E", "#83BED1", "#D6ECED"), pelagia),
    Scene("contour-isles", "Contour Isles", "Отметки высот рисуют архипелаг, который дрейфует во сне.", ("#15160C", "#70744A", "#ABB16B", "#EAE6BA"), contours),
    Scene("facet-study", "Facet Study", "Вращающийся кристалл на чертёжном поле.", ("#141018", "#7A6581", "#B6A1BB", "#ECE0D7"), facet),
)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--out-dir", type=Path, default=DEFAULT_DIR)
    p.add_argument("--scene", choices=[s.key for s in SCENES], help="generate or check only one scene")
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="compare files without writing")
    mode.add_argument("--list", action="store_true", help="print scene IDs and titles")
    mode.add_argument("--preview", choices=[s.key for s in SCENES], help="print a single frame")
    p.add_argument("--frame", type=int, default=0, help="preview frame index (wraps)")
    args = p.parse_args(argv)
    chosen = [s for s in SCENES if args.scene in (None, s.key)]
    if args.list:
        for s in chosen:
            print(f"{s.key:16} {s.title}")
        return 0
    if args.preview:
        print(next(s for s in SCENES if s.key == args.preview).render(args.frame))
        return 0
    if not args.check:
        args.out_dir.mkdir(exist_ok=True, parents=True)
    ok = True
    for s in chosen:
        data, path = s.encoded(), args.out_dir / (s.key + ".json")
        if args.check:
            if not path.is_file() or path.read_bytes() != data:
                print(f"missing or stale: {path}", file=sys.stderr)
                ok = False
        else:
            if not path.is_file() or path.read_bytes() != data:
                # A partially written scene should not be picked up by a packager.
                from tempfile import NamedTemporaryFile
                with NamedTemporaryFile(dir=path.parent, delete=False) as handle:
                    handle.write(data)
                    temporary = Path(handle.name)
                temporary.chmod(0o644)
                temporary.replace(path)
        print(f"{s.key}: {len(data):,} bytes")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

