"""Tests for scripts/ceiling.py (offline arithmetic, no GPU)."""
from __future__ import annotations

import contextlib
import io
import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "scripts"))

import ceiling  # noqa: E402

HW = {"read_bw_gbs": 1000.0, "prefill_tflops": 100.0, "mfu": 0.5}


def profile(**kw):
    p = {"schema_version": 1, "name": "toy", "hw": dict(HW), "bytes": {"dense": 9e9, "output": 1e9},
         "arch": {}, "depths": [1000]}
    p.update(kw)
    return p


class TestCeiling(unittest.TestCase):
    def test_dense_decode_and_prefill(self):
        p = profile(arch={"kv_bytes_per_token": 1e6, "active_params_b": 10},
                    actual_decode={"1000": 50.0}, actual_prefill={"1000": 1250})
        res = ceiling.evaluate(p)
        row = res["decode"]["1000"]
        self.assertEqual(row["gb_per_step"]["kv"], 1.0)  # 1 MB * 1000 tokens
        self.assertEqual(row["decode_tok_s"], [90.9, 90.9])  # 1000 GB/s / 11 GB
        self.assertEqual(row["bound_ratio"], 1.0)
        self.assertEqual(row["pct_of_ceiling"], [55.0, 55.0])
        self.assertEqual(res["prefill_tok_s"], 2500)  # 100 TFLOPS * 0.5 / (2 * 10B)
        self.assertEqual(res["prefill_pct"], {"1000": 50.0})

    def test_prefill_tflops_never_changes_decode(self):
        a = ceiling.evaluate(profile())["decode"]["1000"]["decode_tok_s"]
        b = ceiling.evaluate(profile(hw=dict(HW, prefill_tflops=1.0)))["decode"]["1000"]["decode_tok_s"]
        self.assertEqual(a, b)

    def test_moe_expert_union_grows_with_verified_tokens(self):
        base = {"bytes": {"dense": 0, "output": 0, "experts": 64e9}, "arch": {"top_k": 8, "n_experts": 64}}
        one = ceiling.evaluate(profile(**base))["decode"]["1000"]["gb_per_step"]["main"]
        self.assertEqual(one, 8.0)  # 8/64 of the experts
        spec = ceiling.evaluate(profile(**base, spec={"drafts": 1}))["decode"]["1000"]["gb_per_step"]["main"]
        self.assertAlmostEqual(spec, 64 * (1 - (56 / 64) ** 2), places=3)

    def test_kv_cap_and_recurrent_state(self):
        p = profile(arch={"kv_bytes_per_token": 1e6, "kv_active_tokens_cap": 100, "recurrent_state_gb": 0.5})
        self.assertEqual(ceiling.evaluate(p)["decode"]["1000"]["gb_per_step"]["kv"], 0.6)

    def test_looped_layers_give_a_range_and_wide_bound_warns(self):
        p = profile(arch={"loop_passes": 3, "looped_dense_gb": 10.0})  # 10 GB base, +20 GB conservative
        out, err = io.StringIO(), io.StringIO()
        with tempfile.TemporaryDirectory() as tmp, contextlib.redirect_stdout(out), \
                contextlib.redirect_stderr(err):
            path = pathlib.Path(tmp) / "p.json"
            path.write_text(json.dumps(p))
            self.assertEqual(ceiling.main([str(path)]), 0)
        row = json.loads(out.getvalue())["decode"]["1000"]
        self.assertEqual(row["decode_tok_s"], [33.3, 100.0])
        self.assertTrue(row["wide_bound"])
        self.assertIn("WIDE_BOUND", err.getvalue())
        cached = ceiling.evaluate(profile(hw=dict(HW, cache_bw_gbs=4000.0),
                                          arch={"loop_passes": 3, "looped_dense_gb": 10.0}))
        self.assertEqual(cached["decode"]["1000"]["decode_tok_s"], [33.3, 66.7])  # 10/1000 + 20/4000 s

    def test_speculative_step_cost_and_per_depth_accept(self):
        p = profile(depths=[1000, 2000],
                    spec={"drafts": 3, "draft_layer_gb": 0.5, "draft_head_gb": 0.5, "accept": {"1000": 2.0}})
        p["spec"]["accept"]["2000"] = 0.0
        res = ceiling.evaluate(p)["decode"]
        self.assertEqual(res["1000"]["gb_per_step"]["draft"], 3.0)  # 3 autoregressive passes
        self.assertEqual(res["1000"]["decode_tok_s"], [230.8, 230.8])  # 3 tokens / 13 ms
        p["spec"]["accept"]["2000"] = 0.5
        self.assertEqual(ceiling.evaluate(p)["decode"]["2000"]["tokens_per_step"], 1.5)
        del p["spec"]["accept"]["2000"]
        with self.assertRaisesRegex(ValueError, "no entry for depth 2000"):
            ceiling.evaluate(p)
        block = ceiling.evaluate(profile(spec={"drafts": 7, "draft_passes": 1, "draft_layer_gb": 1.0}))
        self.assertEqual(block["decode"]["1000"]["gb_per_step"]["draft"], 1.0)

    def test_dispatch_floor(self):
        p = profile(hw=dict(HW, graph_dispatch_us=10.0), arch={"kernels_per_step": 2000})
        row = ceiling.evaluate(p)["decode"]["1000"]
        self.assertEqual(row["dispatch_floor_ms"], 20.0)
        self.assertTrue(row["dispatch_bound"])
        self.assertEqual(row["decode_tok_s"], [50.0, 50.0])

    def test_schema_version_is_checked(self):
        with self.assertRaisesRegex(ValueError, "schema_version"):
            ceiling.evaluate(profile(schema_version=2))


if __name__ == "__main__":
    unittest.main()
