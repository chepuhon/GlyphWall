#!/usr/bin/env python3
"""Tests for the checked-in Python-built art. No framework/dependencies beyond stdlib."""
import itertools
import json
import re
import statistics
import sys
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import generate_scenes as art

KEYS = {"id", "title", "subtitle", "cols", "rows", "fps", "palette", "frames"}


class SceneTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.by_id = {s.key: json.loads((art.DEFAULT_DIR / (s.key + ".json")).read_bytes())
                     for s in art.SCENES}

    def test_ten_original_scenes_with_stable_keys(self):
        self.assertEqual(len(art.SCENES), 10)
        self.assertEqual(len(self.by_id), 10)
        distinct_titles = set()
        for key, d in self.by_id.items():
            with self.subTest(scene=key):
                self.assertEqual(set(d), KEYS)
                self.assertEqual(key, d["id"])
                self.assertRegex(key, r"^[a-z][a-z0-9-]*$")
                self.assertTrue(d["subtitle"].strip())
                self.assertTrue(d["title"].strip())
                distinct_titles.add(d["title"])
        self.assertEqual(len(distinct_titles), 10)

    def test_all_800_frames_are_fixed_printable_ascii(self):
        for key, d in self.by_id.items():
            with self.subTest(scene=key):
                self.assertEqual((d["cols"], d["rows"], d["fps"]), (96, 32, 10))
                self.assertEqual(len(d["frames"]), 80)
                self.assertEqual(len(d["palette"]), 4)
                for color in d["palette"]:
                    self.assertRegex(color, r"^#[0-9A-Fa-f]{6}$")
                for i, frame in enumerate(d["frames"]):
                    rows = frame.split("\n")
                    self.assertEqual(len(rows), d["rows"], i)
                    self.assertTrue(all(len(r) == d["cols"] for r in rows), i)
                    self.assertTrue(all(re.fullmatch(r"[ -~]+", r) for r in rows), i)

    def test_regeneration_reproduces_distributed_files_byte_for_byte(self):
        for s in art.SCENES:
            with self.subTest(scene=s.key):
                self.assertEqual(s.encoded(), (art.DEFAULT_DIR / (s.key + ".json")).read_bytes())

    def test_animation_really_moves_and_returns_to_identical_phase(self):
        for s in art.SCENES:
            with self.subTest(scene=s.key):
                frames = self.by_id[s.key]["frames"]
                self.assertEqual(len(set(frames)), len(frames))
                self.assertEqual(s.render(-1), frames[-1])
                self.assertEqual(s.render(len(frames)), frames[0])
                t0, t1 = art.Frame(), art.Frame()
                s.draw(t0, 0)
                s.draw(t1, 1)
                self.assertEqual(t0.finish(), t1.finish())
                # The last->first step should resemble an ordinary time step,
                # not a splice that jumps to a new random composition.
                changes = [sum(a != b for a, b in zip(u, v))
                           for u, v in zip(frames, frames[1:] + frames[:1])]
                self.assertGreater(min(changes), 0)
                self.assertLessEqual(changes[-1], 2.2 * statistics.median(changes))

    def test_compositions_are_not_recoloured_duplicates(self):
        for index in (0, 17, 49):
            masks = [(key, {i for i, c in enumerate(d["frames"][index]) if c not in " \n"})
                     for key, d in self.by_id.items()]
            for (name_a, a), (name_b, b) in itertools.combinations(masks, 2):
                with self.subTest(a=name_a, b=name_b, frame=index):
                    self.assertLess(len(a & b) / len(a | b), .42)

    def test_decoded_catalog_has_a_bounded_size(self):
        total = sum(len(f) for d in self.by_id.values() for f in d["frames"])
        self.assertLess(total, 2_500_000)


if __name__ == "__main__":
    unittest.main()

