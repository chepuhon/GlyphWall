#!/usr/bin/env python3
"""Create docs/scene-gallery.svg from actual animation frames. No fonts are bundled."""
import argparse
from html import escape
from pathlib import Path

import generate_scenes as art

ROOT = Path(__file__).resolve().parents[1]


def svg():
    # Coordinates are absolute so local monospace font metrics do not affect alignment.
    width, height = 1040, 1690
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-labelledby="name description">',
             '<title id="name">GlyphWall / ASCII studies, first collection</title>',
             '<desc id="description">Ten still frames from original, looped Python ASCII scenes. The application displays animated versions.</desc>',
             '<rect width="100%" height="100%" fill="#0b1014"/>',
             '<g font-family="ui-monospace,Menlo,Consolas,monospace">',
             '<text x="25" y="40" fill="#dbe5e8" font-size="24">GlyphWall</text>',
             '<text x="26" y="64" fill="#8ca1a6" font-size="12" letter-spacing="2">ASCII STUDIES / COLLECTION 01</text>']
    for n, s in enumerate(art.SCENES):
        x, y = 24 + n % 2 * 503, 90 + n // 2 * 316
        bg, muted, accent, light = s.palette
        parts.extend([f'<g transform="translate({x} {y})"><rect width="488" height="300" rx="14" fill="{bg}" stroke="#283339"/>',
                      f'<text x="16" y="25" fill="{light}" font-size="13">{n+1:02d} / {escape(s.title)}</text>',
                      f'<text x="458" y="25" text-anchor="end" fill="{muted}" font-size="10">08 SEC</text>'])
        for row, line in enumerate(s.render(17).split("\n")):
            runs, j = [], 0
            def shade(c):
                return muted if c in ".,':" else light if c in "+*#@O" else accent
            while j < len(line):
                if line[j] == " ":
                    j += 1
                    continue
                start = j
                color = shade(line[j])
                while j < len(line) and line[j] != " " and shade(line[j]) == color:
                    j += 1
                runs.append(f'<tspan x="{16 + start*4.73:.2f}" fill="{color}" textLength="{(j-start)*4.73:.2f}" lengthAdjust="spacingAndGlyphs">{escape(line[start:j])}</tspan>')
            if runs:
                parts.append(f'<text xml:space="preserve" y="{48 + row*7.7:.1f}" font-size="8.1">' + "".join(runs) + '</text>')
        parts.append('</g>')
    parts.append('</g></svg>')
    return '\n'.join(parts) + '\n'


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "docs/scene-gallery.svg")
    options = parser.parse_args()
    options.output.parent.mkdir(exist_ok=True, parents=True)
    options.output.write_text(svg(), encoding="utf-8")

