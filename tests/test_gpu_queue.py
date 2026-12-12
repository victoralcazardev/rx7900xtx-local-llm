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

    def test_refuses_all_six_server_binaries(self):
        expected = {
            "llama-server",
            "maya-ik2",
            "maya-qwen4moe",
            "nib",
            "strata",
            "strata-q4-lite",
            "amd-engine-serv",
        }
        shim_dir = self.dir / "bin"
        shim_dir.mkdir()
        captured = self.dir / "pgrep_pattern.txt"
        pgrep_shim = shim_dir / "pgrep"
        pgrep_shim.write_text(
            "#!/bin/sh\n"
            f'printf "%s\\n" "$2" > "{captured}"\n'
            'for n in $(printf "%s" "$2" | tr "|" " "); do\n'
            '  [ "$n" = "$FAKE_RUNNING_BIN" ] && exit 0\n'
            "done\n"
            "exit 1\n"
        )
        pgrep_shim.chmod(0o755)
        base_env = dict(self.env, PATH=f"{shim_dir}:{self.env.get('PATH', '')}")

        for binary in sorted(expected):
            env = dict(base_env, FAKE_RUNNING_BIN=binary)
            res = subprocess.run(
                [str(QUEUE), "--", "true"],
                env=env,
                stderr=subprocess.PIPE,
                text=True,
                timeout=30,
            )
            self.assertEqual(res.returncode, 3, f"{binary} did not trigger exit 3")
            self.assertIn("already running", res.stderr)

        pattern = captured.read_text().strip()
        self.assertEqual(set(pattern.split("|")), expected)

        env = dict(base_env, FAKE_RUNNING_BIN="unrelated-binary")
        res = subprocess.run(
            [str(QUEUE), "--", "true"],
            env=env,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
        )
        self.assertEqual(res.returncode, 0, res.stderr)


if __name__ == "__main__":
    unittest.main()
