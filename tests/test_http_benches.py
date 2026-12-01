"""Unit tests for engine-agnostic OpenAI HTTP benchmark runners in bench/."""
from __future__ import annotations

from decimal import Decimal
import pathlib
import random
import sys
import unittest

BENCH_DIR = pathlib.Path(__file__).resolve().parent.parent / "bench"
sys.path.insert(0, str(BENCH_DIR))

import depth_http  # noqa: E402
import gsm8k_http  # noqa: E402
import needle_http  # noqa: E402


class TestDepthHttp(unittest.TestCase):
    def test_corpus_loads_repo_docs(self):
        text = depth_http.corpus()
        self.assertGreater(len(text), 10_000)

    def test_summarize_rows_computes_medians_and_handles_missing_timings(self):
        rows = [
            {"prompt_tokens": 8000, "gen": 256, "pp": 3000.0, "tg": 100.0,
             "mtp_tok_per_round": 2.1, "mtp_avg_accepted": 1.1234},
            {"prompt_tokens": 8000, "gen": 256, "pp": 3200.0, "tg": 110.0,
             "mtp_tok_per_round": 2.2, "mtp_avg_accepted": 1.2},
            {"prompt_tokens": 8000, "gen": 256, "pp": 3100.0, "tg": 105.0,
             "mtp_tok_per_round": 2.0, "mtp_avg_accepted": None},
        ]
        res = depth_http.summarize_rows("nib", 8192, rows)
        self.assertEqual(res["pp"], 3100.0)
        self.assertEqual(res["tg"], 105.0)
        self.assertEqual(res["accept"], [1.123, 1.2, None])

        no_timings = [{"prompt_tokens": 512, "gen": 64, "pp": None, "tg": None}]
        res_none = depth_http.summarize_rows("x", 512, no_timings)
        self.assertIsNone(res_none["pp"])
        self.assertIsNone(res_none["tg"])


class TestGsm8kHttp(unittest.TestCase):
    def test_answer_of_parses_last_number(self):
        cases = [
            ("Step 1: 10 + 5 = 15\n#### 15", Decimal("15")),
            ("Total is $1,234.50.", Decimal("1234.50")),
            ("Difference: -42", Decimal("-42")),
            ("no numbers here", None),
            (None, None),
        ]
        for text, expected in cases:
            with self.subTest(text=text):
                self.assertEqual(gsm8k_http.answer_of(text), expected)


class TestNeedleHttp(unittest.TestCase):
    def test_build_is_deterministic_and_embeds_all_needles(self):
        pool = [f"Question {i}: what is {i} plus {i + 1}?" for i in range(50)]
        prompt1, facts1 = needle_http.build(random.Random(42), pool, 400, 4, 3.6)
        prompt2, facts2 = needle_http.build(random.Random(42), pool, 400, 4, 3.6)
        self.assertEqual(prompt1, prompt2)
        self.assertEqual(facts1, facts2)
        self.assertEqual(len(facts1), 4)
        for name, code, pct in facts1:
            self.assertIn(f"access code for the {name} vault is {code}.", prompt1)
            self.assertTrue(0 <= pct <= 100)


if __name__ == "__main__":
    unittest.main()
