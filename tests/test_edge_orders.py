"""Tests for story.edge_orders — impact order 1/2/3 + via, from one card's own graph.

Run: python -m unittest tests.test_edge_orders -v
"""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from src.story import edge_orders  # noqa: E402


def e(a, b):
    return {"from": a, "to": b}


class TestEdgeOrders(unittest.TestCase):
    def test_one_two_three_and_via(self):
        rels = [e("AMD", "Microsoft"),        # both named → 1
                e("AMD", "NVIDIA"),           # A → B     → 2 via AMD
                e("Symbotic", "NVIDIA"),      # B ← C     → 3 via NVIDIA (direction doesn't matter)
                e("Symbotic", "Walmart"),     # deeper    → capped at 3, via Symbotic
                e("X", "Y")]                  # not connected to the story → background
        self.assertEqual(edge_orders(rels, {"AMD", "Microsoft"}),
                         [(1, None), (2, "AMD"), (3, "NVIDIA"), (3, "Symbotic"), (None, None)])

    def test_shortest_path_wins(self):
        rels = [e("A", "B"), e("B", "C"), e("A", "C")]   # C is also directly hit by A
        self.assertEqual(edge_orders(rels, {"A"}), [(2, "A"), (2, "B"), (2, "A")])

    def test_no_named_company_means_all_background(self):
        self.assertEqual(edge_orders([e("A", "B")], set()), [(None, None)])


if __name__ == "__main__":
    unittest.main()
