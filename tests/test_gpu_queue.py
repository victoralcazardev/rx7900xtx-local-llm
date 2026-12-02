"""Tests for bench/gpu_queue.sh: flock serialization and exit-code propagation (no GPU)."""
from __future__ import annotations

import os
import pathlib
import subprocess
import tempfile
import unittest

QUEUE = pathlib.Path(__file__).resolve().parent.parent / "bench" / "gpu_queue.sh"


class TestGpuQueue(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)
        self.env = dict(os.environ, GPU_QUEUE_LOCK=str(self.dir / "gpu.lock"))

    def tearDown(self):
        self.tmp.cleanup()

    def queue(self, *args):
        return subprocess.Popen([str(QUEUE), "--allow-running", *args], env=self.env,
                                stderr=subprocess.PIPE, text=True)

    def test_two_jobs_are_serialized(self):
        jobs = []
        for name in ("a", "b"):
            out = self.dir / name
            script = f"date +%s.%N > {out}; sleep 0.6; date +%s.%N >> {out}"
            jobs.append(self.queue("--", "sh", "-c", script))
        for job in jobs:
            job.communicate(timeout=30)
            self.assertEqual(job.returncode, 0)
        spans = sorted(tuple(map(float, (self.dir / n).read_text().split())) for n in ("a", "b"))
        (start1, end1), (start2, _) = spans
        self.assertGreaterEqual(start2, end1)
        self.assertGreater(end1 - start1, 0.5)

    def test_nonzero_exit_propagates(self):
        job = self.queue("--", "sh", "-c", "exit 7")
        _, err = job.communicate(timeout=30)
        self.assertEqual(job.returncode, 7)
        self.assertIn("exit=7", err)

    def test_runner_stops_at_first_failing_arm(self):
        runner = self.dir / "arm.sh"
        log = self.dir / "arms"
        runner.write_text(f'#!/bin/sh\necho "$1" >> {log}\n[ "$1" != cand ]\n')
        runner.chmod(0o755)
        job = self.queue("--runner", str(runner), "ctl", "cand", "ctl")
        job.communicate(timeout=30)
        self.assertEqual(job.returncode, 1)
        self.assertEqual(log.read_text().split(), ["ctl", "cand"])


if __name__ == "__main__":
    unittest.main()
