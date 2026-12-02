"""Unit tests for engine-agnostic OpenAI HTTP benchmark runners in bench/."""
from __future__ import annotations

from decimal import Decimal
import contextlib
import http.server
import io
import json
import pathlib
import random
import sys
import threading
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
        # Rows without loop/timing_source (older callers) default safely.
        self.assertEqual(res_none["loops"], 0)
        self.assertEqual(res_none["timing_source"], "timings")

    def test_summarize_rows_counts_loops_and_warns(self):
        rows = [{"prompt_tokens": 10, "gen": 5, "pp": 1.0, "tg": 2.0, "loop": True,
                 "timing_source": "sse"},
                {"prompt_tokens": 10, "gen": 5, "pp": 1.0, "tg": 2.0, "loop": False,
                 "timing_source": "sse"}]
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            res = depth_http.summarize_rows("x", 64, rows)
        self.assertEqual(res["loops"], 1)
        self.assertEqual(res["timing_source"], "sse")
        self.assertIn("repetition loop", err.getvalue())

    def test_is_looping(self):
        self.assertTrue(depth_http.is_looping("the same phrase again " * 40))
        varied = " ".join(f"word{i}" for i in range(200))
        self.assertFalse(depth_http.is_looping(varied))
        self.assertFalse(depth_http.is_looping("short loop " * 5))  # too few n-grams
        self.assertFalse(depth_http.is_looping(""))

    def test_parse_sse_stream_rates_from_usage(self):
        ticks = iter([2.0, 4.0])  # t_first, t_end
        lines = [
            ": keep-alive", "",
            'data: {"choices":[{"delta":{"role":"assistant"}}]}',
            'data: {"choices":[{"delta":{"reasoning_content":"hm"}}]}',
            b'data: {"choices":[{"delta":{"content":" ok"}}]}',
            'data: {"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":21}}',
            "data: [DONE]",
        ]
        s = depth_http.parse_sse_stream(lines, 0.0, lambda: next(ticks))
        self.assertEqual(s["text"], "hm ok")
        self.assertEqual(s["pp"], 50.0)
        self.assertEqual(s["tg"], 10.0)

    def test_parse_sse_stream_without_usage_leaves_rates_none(self):
        ticks = iter([1.0, 2.0])
        lines = ['data: {"choices":[{"delta":{"content":"a"}}]}', "data: [DONE]"]
        s = depth_http.parse_sse_stream(lines, 0.0, lambda: next(ticks))
        self.assertIsNone(s["pp"])
        self.assertIsNone(s["tg"])
        one = iter([1.0, 2.0])
        lines = ['data: {"choices":[{"delta":{"content":"a"}}],'
                 '"usage":{"prompt_tokens":5,"completion_tokens":1}}']
        s = depth_http.parse_sse_stream(lines, 0.0, lambda: next(one))
        self.assertEqual(s["pp"], 5.0)
        self.assertIsNone(s["tg"])  # needs completion_tokens > 1


def mock_server(timings: bool, loop: bool):
    """Loopback OpenAI chat mock; returns (server, thread)."""
    text = ("I keep thinking the same thought here " * 40) if loop else "ready and fine"

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            usage = {"prompt_tokens": 64, "completion_tokens": 8}
            msg = {"content": "", "reasoning_content": text} if loop else {"content": text}
            if body.get("stream"):
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                key = "reasoning_content" if loop else "content"
                for part in (text[:20], text[20:]):
                    chunk = {"choices": [{"delta": {key: part}}]}
                    self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
                self.wfile.write(f"data: {json.dumps({'choices': [], 'usage': usage})}\n\n".encode())
                self.wfile.write(b"data: [DONE]\n\n")
                return
            r = {"choices": [{"message": msg, "finish_reason": "length"}], "usage": usage}
            if timings:
                r["timings"] = {"prompt_per_second": 1000.0, "predicted_per_second": 50.0}
            data = json.dumps(r).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    th = threading.Thread(target=srv.serve_forever, daemon=True)
    th.start()
    return srv


class TestDepthHttpCli(unittest.TestCase):
    def run_cli(self, timings: bool, loop: bool, mode: str = "auto"):
        srv = mock_server(timings, loop)
        out, err = io.StringIO(), io.StringIO()
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                depth_http.main([str(srv.server_address[1]), "--depths", "64", "--repeats", "2",
                                 "--gen", "8", "--timing-mode", mode])
        finally:
            srv.shutdown()
            srv.server_close()
        return json.loads(out.getvalue().strip().splitlines()[-1]), err.getvalue()

    def test_auto_picks_timings(self):
        res, err = self.run_cli(timings=True, loop=False)
        self.assertEqual(res["timing_source"], "timings")
        self.assertEqual(res["pp"], 1000.0)
        self.assertEqual(res["tg"], 50.0)
        self.assertEqual(res["loops"], 0)
        self.assertEqual(err, "")

    def test_auto_falls_back_to_sse(self):
        res, _ = self.run_cli(timings=False, loop=False)
        self.assertEqual(res["timing_source"], "sse")
        self.assertEqual(res["prompt_tokens"], 64)
        self.assertEqual(res["gen"], [8, 8])
        self.assertIsNotNone(res["pp"])
        self.assertIsNotNone(res["tg"])

    def test_reasoning_only_loop_is_flagged(self):
        res, err = self.run_cli(timings=True, loop=True, mode="timings")
        self.assertEqual(res["loops"], 2)
        self.assertIn("repetition loop", err)
        res, _ = self.run_cli(timings=False, loop=True, mode="sse")
        self.assertEqual(res["loops"], 2)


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
