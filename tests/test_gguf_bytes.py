"""Tests for scripts/gguf_bytes.py on synthetic GGUF v2/v3 headers (no model files)."""
from __future__ import annotations

import contextlib
import io
import json
import pathlib
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "scripts"))

import gguf_bytes  # noqa: E402


def s(text: str) -> bytes:
    raw = text.encode()
    return struct.pack("<Q", len(raw)) + raw


def kv(key: str, vtype: int, payload: bytes) -> bytes:
    return s(key) + struct.pack("<I", vtype) + payload


def tensor(name: str, dims: list[int], ggml_type: int, offset: int = 0) -> bytes:
    return (s(name) + struct.pack("<I", len(dims)) + b"".join(struct.pack("<Q", d) for d in dims)
            + struct.pack("<IQ", ggml_type, offset))


def gguf(version: int, kvs: list[bytes], tensors: list[bytes], pad: int = 0) -> bytes:
    head = b"GGUF" + struct.pack("<IQQ", version, len(tensors), len(kvs))
    return head + b"".join(kvs) + b"".join(tensors) + b"\0" * pad


class TestGgufBytes(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, data: bytes) -> pathlib.Path:
        p = self.dir / "m.gguf"
        p.write_bytes(data)
        return p

    def metadata(self) -> list[bytes]:
        tokens = struct.pack("<IQ", 8, 2) + s("a") + s("bc")  # array of strings
        nested = struct.pack("<IQ", 9, 2) + struct.pack("<IQ", 5, 2) + struct.pack("<ii", 1, 2) \
            + struct.pack("<IQ", 6, 1) + struct.pack("<f", 0.5)  # array of arrays
        return [kv("general.architecture", 8, s("toy")), kv("tokenizer.ggml.tokens", 9, tokens),
                kv("toy.nested", 9, nested), kv("toy.block_count", 4, struct.pack("<I", 2)),
                kv("toy.expert_used_count", 4, struct.pack("<I", 8)),
                kv("general.flag", 7, b"\x01"), kv("toy.scale", 12, struct.pack("<d", 1.5))]

    def test_v2_and_v3_bytes_by_type_and_group(self):
        tensors = [tensor("token_embd.weight", [256, 4], 12),       # Q4_K: 4 blocks * 144
                   tensor("blk.0.attn_q.weight", [64, 2], 8),        # Q8_0: 4 blocks * 34
                   tensor("blk.0.ffn_up_exps.weight", [64, 2, 4], 40),  # NVFP4: 8 * 36
                   tensor("blk.0.ffn_down_shexp.weight", [128], 42),   # Q2_0: 2 * 18
                   tensor("output_norm.weight", [64], 0),            # F32: 256
                   tensor("output.weight", [32, 2], 30)]             # BF16: 128
        for version in (2, 3):
            with self.subTest(version=version):
                res = gguf_bytes.read_gguf(self.write(gguf(version, self.metadata(), tensors, 4096)))
                self.assertEqual(res["gguf_version"], version)
                self.assertEqual(res["n_tensors"], 6)
                self.assertEqual(res["by_type"], {"BF16": 128, "F32": 256, "NVFP4": 288,
                                                  "Q2_0": 36, "Q4_K": 576, "Q8_0": 136})
                self.assertEqual(res["groups"], {"dense": 136 + 36 + 256, "experts": 288,
                                                 "output": 128, "token_embd": 576})
                self.assertEqual(res["tensor_bytes"], 1420)
                self.assertEqual(res["metadata"], {"general.architecture": "toy",
                                                   "toy.block_count": 2,
                                                   "toy.expert_used_count": 8})

    def test_unknown_type_is_rejected(self):
        p = self.write(gguf(3, [], [tensor("x", [32], 99)]))
        with self.assertRaisesRegex(ValueError, "unknown ggml_type 99"):
            gguf_bytes.read_gguf(p)

    def test_non_divisible_element_count_is_rejected(self):
        p = self.write(gguf(3, [], [tensor("x", [33], 8)]))
        with self.assertRaisesRegex(ValueError, "not a multiple"):
            gguf_bytes.read_gguf(p)

    def test_bad_magic_and_version(self):
        with self.assertRaisesRegex(ValueError, "not a GGUF"):
            gguf_bytes.read_gguf(self.write(b"GGML" + b"\0" * 32))
        with self.assertRaisesRegex(ValueError, "unsupported GGUF version 1"):
            gguf_bytes.read_gguf(self.write(gguf(1, [], [])))

    def test_cli_flags_tensor_bytes_above_file_size(self):
        p = self.write(gguf(3, [], [tensor("blk.0.w", [32, 1024], 0)]))  # 128 KiB > file
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = gguf_bytes.main([str(p)])
        self.assertEqual(rc, 1)
        self.assertIn("exceed file size", err.getvalue())
        self.assertEqual(json.loads(out.getvalue())["file"], "m.gguf")  # no directory in output


if __name__ == "__main__":
    unittest.main()
