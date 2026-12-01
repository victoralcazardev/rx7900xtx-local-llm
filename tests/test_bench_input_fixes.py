"""Regression tests for benchmark input handling."""
from __future__ import annotations

import contextlib
import io
import pathlib
import sys
import unittest
from unittest import mock

BENCH_DIR = pathlib.Path(__file__).resolve().parent.parent / "bench"
sys.path.insert(0, str(BENCH_DIR))

import spec_depth_bench  # noqa: E402


class TestSpecDepthVariants(unittest.TestCase):
    def test_unknown_variant_is_rejected_by_argparse(self):
        with mock.patch.object(sys, "argv", ["spec_depth_bench.py", "--run", "--variants", "typo"]), \
             contextlib.redirect_stderr(io.StringIO()) as stderr:
            with self.assertRaises(SystemExit) as ctx:
                spec_depth_bench.main()

        self.assertEqual(ctx.exception.code, 2)
        self.assertIn("invalid choice", stderr.getvalue())
        self.assertIn("dfl5", stderr.getvalue())

    def test_payload_keeps_greedy_default_and_varies_seed_when_sampling(self):
        greedy = spec_depth_bench.build_payload([1, 2], 0.0, 3)
        self.assertEqual((greedy["temperature"], greedy["seed"]), (0.0, 7))
        sampled = [spec_depth_bench.build_payload([1, 2], 1.0, rep) for rep in (2, 3)]
        self.assertEqual([p["temperature"] for p in sampled], [1.0, 1.0])
        self.assertEqual([p["seed"] for p in sampled], [9, 10])


if __name__ == "__main__":
    unittest.main()
