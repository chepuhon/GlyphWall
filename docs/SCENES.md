# The first ten ASCII wallpapers

Every frame here is original procedural art, drawn by `scripts/generate_scenes.py` using Python's standard library. The generator, metadata, generated scene files, and gallery are released under the MIT license. No third-party artwork, assets, fonts, or runtime downloads are needed. The preview uses a system monospace fallback; the app can draw with the system font of its choice. Python is only a build-time authoring tool; packaged JSON plays without Python.

![Ten real frames from GlyphWall](scene-gallery.svg)

| ID | Name | Movement |
| --- | --- | --- |
| rain-glass | Rain Glass | Slanted raindrops fall into expanding puddle rings. |
| tidepool | Tidepool | Six offset wave fronts interfere, with little foamy crests. |
| orbitarium | Orbitarium | Three satellites orbit an amber sun on different inclined ellipses. |
| outbound | Outbound | Radiating stars accelerate into trails around a vanishing point. |
| nightline | Nightline | A three-car tram crosses a lit skyline under a thin moon. |
| sungrid | Sungrid | A striped sun hovers beyond a moving perspective road grid. |
| auroral-veil | Auroral Veil | Two ribbons of polar light hang over a low fixed ridge. |
| pelagia | Pelagia | A translucent jellyfish swims through slowly rising bubbles. |
| contour-isles | Contour Isles | Moving hills pass through bands of topographic contours. |
| facet-study | Facet Study | A rotating asymmetric crystal is outlined in a drafting frame. |

## Regenerate and verify

From the repository root, using Python 3.8+:

```sh
python3 scripts/generate_scenes.py --list
python3 scripts/generate_scenes.py --preview orbitarium --frame 16
python3 scripts/generate_scenes.py
python3 scripts/generate_scenes.py --check
python3 -m unittest discover -s scripts/tests -p 'test_scenes.py' -v
python3 scripts/generate_scene_gallery.py
```

All ten scenes have 96 columns × 32 rows, 80 unique frames, 10 frames per second, and an 8-second loop. Blank cells are background; spaces at the right edge are intentional and should not be trimmed. Each scene is one compact UTF-8 JSON object with the keys `id, title, subtitle, palette, cols, rows, fps, frames`. Palettes contain four #RRGGBB entries in order: background, shadow, accent, highlight. Each frame has exactly 31 newline separators and no trailing newline. The runtime can select frame `floor(elapsedSeconds * fps) % frames.count`; do not append a duplicate first frame. Playback speed scales elapsed time, not the precomputed data. `--out-dir PATH` targets a separate asset folder; `--scene ID` selects one scene.

The tests compare checked-in assets with regeneration, verify every cell's printable ASCII encoding and frame geometry, check one full period and the seam transition, and ensure the art differs spatially rather than merely by palette. The generated JSON is deterministic and JSON only; custom imports do not need to execute Python code.

