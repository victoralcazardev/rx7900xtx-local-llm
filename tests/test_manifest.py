"""Unit tests for scripts/manifest.py (stdlib unittest only).

Covers manifest loading, profile resolution, and validation rules against small
TOML fixtures written to a temp directory, plus a check that the repository's
real models.toml loads and validates cleanly (file existence is stubbed so this
never touches actual GGUF weights or the GPU).
"""
from __future__ import annotations

import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "scripts"))

import manifest  # noqa: E402


def _write(path: pathlib.Path, content: str) -> pathlib.Path:
    path.write_text(content)
    return path


MODELS_TOML_MINIMAL = """
[defaults]
port = 8080
flags = ["-fa", "on"]

[models.solo]
gguf = "solo/solo.gguf"
backend = "hip"

[models.solo.profiles.default]
context = 131072
kv = ["q8_0", "q8_0"]

[models.multi]
gguf = "multi/multi.gguf"
backend = "vulkan"

[models.multi.profiles.a]
context = 131072
kv = ["f16", "f16"]

[models.multi.profiles.b]
context = 204800
kv = ["f16", "f16"]
"""

LOCAL_TOML_MINIMAL = """
models_root = "{root}"

[engines]
vulkan = "{root}/engines/vulkan"
hip = "{root}/engines/hip"
"""


class ManifestFixture(unittest.TestCase):
    """Builds a temp models.toml + local.toml pair, mirroring the real layout."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.models_path = _write(self.root / "models.toml", MODELS_TOML_MINIMAL)
        # as_posix(): the temp path goes into a TOML basic (double-quoted) string, where a
        # Windows backslash would be read as an escape sequence.
        self.local_path = _write(
            self.root / "local.toml", LOCAL_TOML_MINIMAL.format(root=self.root.as_posix())
        )

    def load(self, models_toml: str | None = None) -> manifest.Manifest:
        models_path = self.models_path
        if models_toml is not None:
            models_path = _write(self.root / "models-alt.toml", models_toml)
        return manifest.load(manifest=models_path, local=self.local_path)


class TestLoad(ManifestFixture):
    def test_loads_defaults_and_models(self):
        m = self.load()
        self.assertEqual(m.default_port, 8080)
        self.assertEqual(m.default_flags, ["-fa", "on"])
        self.assertEqual(m.models_root, self.root)
        self.assertEqual(set(m.models), {"solo", "multi"})
        self.assertFalse(m.allow_low_context)

    def test_engines_parsed_and_empty_values_dropped(self):
        # as_posix(): avoid a Windows backslash being read as a TOML escape sequence.
        root = self.root.as_posix()
        local_toml = f"""
models_root = "{root}"

[engines]
vulkan = "{root}/engines/vulkan"
hip = ""
"""
        local_path = _write(self.root / "local2.toml", local_toml)
        m = manifest.load(manifest=self.models_path, local=local_path)
        self.assertEqual(set(m.engines), {"vulkan"})

    def test_build_hip_runtime_lib_read(self):
        # The same local.toml [build] table scripts/build_engine.py reads (a file, not a folder).
        lib = self.root / "rocm" / "lib" / "libamdhip64.so.7.16.0-0000000"
        local_path = _write(
            self.root / "local-build.toml",
            LOCAL_TOML_MINIMAL.format(root=self.root.as_posix())
            + f'\n[build]\nhip_runtime_lib = "{lib.as_posix()}"\n',
        )
        m = manifest.load(manifest=self.models_path, local=local_path)
        self.assertEqual(m.hip_runtime_lib, lib)
        self.assertIsNone(self.load().hip_runtime_lib)  # no [build] table: not set

    def test_missing_local_toml_raises(self):
        missing = self.root / "does-not-exist.toml"
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.load(manifest=self.models_path, local=missing)
        self.assertIn("Copy local.example.toml", str(ctx.exception))


    def test_model_without_profiles_raises(self):
        bad = MODELS_TOML_MINIMAL + "\n[models.empty]\ngguf = \"empty/e.gguf\"\nbackend = \"hip\"\n"
        with self.assertRaises(manifest.ManifestError):
            self.load(models_toml=bad)

    def test_allow_low_context_flag_read(self):
        bad = "allow_low_context = true\n" + MODELS_TOML_MINIMAL
        m = self.load(models_toml=bad)
        self.assertTrue(m.allow_low_context)

    def test_env_var_overrides_used_when_no_explicit_path(self):
        with mock.patch.dict(
            "os.environ",
            {"MODELS_MANIFEST": str(self.models_path), "LOCAL_MANIFEST": str(self.local_path)},
        ):
            m = manifest.load()
        self.assertEqual(set(m.models), {"solo", "multi"})

    def test_no_defaults_means_no_default_alias(self):
        m = self.load()
        self.assertIsNone(m.default_alias)
        self.assertIsNone(m.default_profile)

    def test_default_alias_and_profile_read(self):
        toml = MODELS_TOML_MINIMAL.replace(
            "[defaults]\nport = 8080",
            '[defaults]\nport = 8080\ndefault_alias = "multi"\ndefault_profile = "b"',
        )
        m = self.load(models_toml=toml)
        self.assertEqual(m.default_alias, "multi")
        self.assertEqual(m.default_profile, "b")

    def test_default_alias_must_resolve(self):
        toml = MODELS_TOML_MINIMAL.replace(
            "[defaults]\nport = 8080",
            '[defaults]\nport = 8080\ndefault_alias = "nope"\ndefault_profile = "b"',
        )
        with self.assertRaises(manifest.ManifestError):
            self.load(models_toml=toml)

    def test_default_alias_without_default_profile_raises(self):
        toml = MODELS_TOML_MINIMAL.replace(
            "[defaults]\nport = 8080",
            '[defaults]\nport = 8080\ndefault_alias = "multi"',
        )
        with self.assertRaises(manifest.ManifestError):
            self.load(models_toml=toml)


class TestLocalManifestDiscovery(ManifestFixture):
    def _discover(self, names: list[str], *, windows: bool = False, env: str | None = None):
        for name in names:
            _write(self.root / name, LOCAL_TOML_MINIMAL.format(root=self.root.as_posix()))
        values = {"MODELS_MANIFEST": str(self.models_path)}
        if env is not None:
            values["LOCAL_MANIFEST"] = env
        else:
            (self.root / "local.toml").unlink(missing_ok=True)
        with mock.patch.object(manifest, "REPO", self.root), \
             mock.patch.object(manifest, "IS_WINDOWS", windows), \
             mock.patch.dict("os.environ", values, clear=True):
            return manifest.load()

    def test_single_machine_config_is_discovered(self):
        _write(self.root / "local.toml", "")
        (self.root / "local.toml").unlink()
        m = self._discover(["local.workstation.toml", "local.example.toml"])
        self.assertEqual(m.models_root, self.root)

    def test_platform_preferred_machine_config_is_discovered(self):
        _write(self.root / "local.linux.toml", 'models_root = "/linux"\n[engines]\n')
        _write(self.root / "local.windows.toml", 'models_root = "/windows"\n[engines]\n')
        (self.root / "local.toml").unlink(missing_ok=True)
        values = {"MODELS_MANIFEST": str(self.models_path)}
        with mock.patch.object(manifest, "REPO", self.root), \
             mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.dict("os.environ", values, clear=True):
            self.assertEqual(manifest.load().models_root, pathlib.Path("/linux"))
        with mock.patch.object(manifest, "REPO", self.root), \
             mock.patch.object(manifest, "IS_WINDOWS", True), \
             mock.patch.dict("os.environ", values, clear=True):
            self.assertEqual(manifest.load().models_root, pathlib.Path("/windows"))

    def test_ambiguous_machine_configs_report_candidates(self):
        with self.assertRaises(manifest.ManifestError) as ctx:
            self._discover(["local.alpha.toml", "local.beta.toml"])
        self.assertIn("local.alpha.toml", str(ctx.exception))
        self.assertIn("local.beta.toml", str(ctx.exception))

    def test_local_manifest_environment_override_beats_default_local(self):
        _write(self.root / "local.toml", 'models_root = "/default"\n')
        custom = _write(
            self.root / "local.custom.toml",
            LOCAL_TOML_MINIMAL.format(root=self.root.as_posix()),
        )
        m = self._discover([], env=str(custom))
        self.assertEqual(m.models_root, self.root)

    def test_toml_decode_failure_is_manifest_error(self):
        malformed = _write(self.root / "bad-local.toml", "models_root = [\n")
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.load(manifest=self.models_path, local=malformed)
        self.assertIn("bad-local.toml", str(ctx.exception))

    def test_missing_required_local_key_is_manifest_error(self):
        missing_key = _write(self.root / "missing-root.toml", "[engines]\n")
        with self.assertRaises(manifest.ManifestError):
            manifest.load(manifest=self.models_path, local=missing_key)
    def test_missing_required_engines_key_is_manifest_error(self):
        missing_key = _write(
            self.root / "missing-engines.toml",
            f'models_root = "{self.root.as_posix()}"\n',
        )
        with self.assertRaises(manifest.ManifestError):
            manifest.load(manifest=self.models_path, local=missing_key)



class TestRunningServers(unittest.TestCase):
    def test_pgrep_no_match_is_empty_list(self):
        result = mock.Mock(returncode=1, stdout="", stderr="")
        with mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.object(manifest.subprocess, "run", return_value=result):
            self.assertEqual(manifest.running_servers(), [])

    def test_command_failure_is_distinct_from_no_match(self):
        result = mock.Mock(returncode=2, stdout="", stderr="pgrep failed")
        with mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.object(manifest.subprocess, "run", return_value=result):
            self.assertIsNone(manifest.running_servers())

    def test_command_and_output_parse_failures_return_none(self):
        with mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.object(manifest.subprocess, "run", side_effect=OSError("missing pgrep")):
            self.assertIsNone(manifest.running_servers())
        result = mock.Mock(returncode=0, stdout="not-a-pid", stderr="")
        with mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.object(manifest.subprocess, "run", return_value=result):
            self.assertIsNone(manifest.running_servers())
    def test_pgrep_also_matches_the_maya_engine(self):
        result = mock.Mock(returncode=0, stdout="123\n", stderr="")
        with mock.patch.object(manifest, "IS_WINDOWS", False), \
             mock.patch.object(manifest.subprocess, "run", return_value=result) as run:
            self.assertEqual(manifest.running_servers(), [123])
        self.assertEqual(run.call_args.args[0], ["pgrep", "-x", "llama-server|maya-ik2|nib|amd-engine-serv"])

    def test_windows_tasklist_no_match_and_parse_failure_are_distinct(self):
        no_match = mock.Mock(
            returncode=0, stdout="INFO: No tasks are running which match the specified criteria.\n"
        )
        with mock.patch.object(manifest, "IS_WINDOWS", True), \
             mock.patch.object(manifest.subprocess, "run", return_value=no_match):
            self.assertEqual(manifest.running_servers(), [])
        malformed = mock.Mock(returncode=0, stdout="", stderr="")
        with mock.patch.object(manifest, "IS_WINDOWS", True), \
             mock.patch.object(manifest.subprocess, "run", return_value=malformed):
            self.assertIsNone(manifest.running_servers())



class TestResolve(ManifestFixture):
    def test_unknown_alias_raises(self):
        m = self.load()
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.resolve(m, "nope", None)
        self.assertIn("unknown model", str(ctx.exception))

    def test_single_profile_auto_selected(self):
        m = self.load()
        model, profile_name, profile = manifest.resolve(m, "solo", None)
        self.assertEqual(profile_name, "default")
        self.assertEqual(profile["context"], 131072)

    def test_multi_profile_requires_explicit_choice(self):
        m = self.load()
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.resolve(m, "multi", None)
        self.assertIn("pick one with --profile", str(ctx.exception))

    def test_multi_profile_explicit_choice_resolves(self):
        m = self.load()
        model, profile_name, profile = manifest.resolve(m, "multi", "b")
        self.assertEqual(profile_name, "b")
        self.assertEqual(profile["context"], 204800)

    def test_unknown_profile_raises(self):
        m = self.load()
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.resolve(m, "multi", "nope")
        self.assertIn("no profile 'nope'", str(ctx.exception))

    def test_no_alias_uses_default_alias_and_profile(self):
        toml = MODELS_TOML_MINIMAL.replace(
            "[defaults]\nport = 8080",
            '[defaults]\nport = 8080\ndefault_alias = "multi"\ndefault_profile = "b"',
        )
        m = self.load(models_toml=toml)
        model, profile_name, profile = manifest.resolve(m, None, None)
        self.assertEqual(model.alias, "multi")
        self.assertEqual(profile_name, "b")
        self.assertEqual(profile["context"], 204800)

    def test_no_alias_with_explicit_profile_overrides_default_profile(self):
        toml = MODELS_TOML_MINIMAL.replace(
            "[defaults]\nport = 8080",
            '[defaults]\nport = 8080\ndefault_alias = "multi"\ndefault_profile = "b"',
        )
        m = self.load(models_toml=toml)
        model, profile_name, profile = manifest.resolve(m, None, "a")
        self.assertEqual(model.alias, "multi")
        self.assertEqual(profile_name, "a")

    def test_no_alias_without_defaults_raises(self):
        m = self.load()
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.resolve(m, None, None)
        self.assertIn("no alias given", str(ctx.exception))


class TestHarnessEntry(unittest.TestCase):
    def test_at_or_above_262k_context(self):
        self.assertEqual(manifest.harness_entry(manifest.LOCAL_262K_CONTEXT), "local-262k")
        self.assertEqual(manifest.harness_entry(manifest.LOCAL_262K_CONTEXT + 1), "local-262k")

    def test_larger_context_gets_its_window_named_entry(self):
        self.assertEqual(manifest.harness_entry(315392), "local-315k")

    def test_below_262k_context_has_no_entry(self):
        self.assertIsNone(manifest.harness_entry(manifest.MIN_CONTEXT))
        self.assertIsNone(manifest.harness_entry(manifest.LOCAL_262K_CONTEXT - 1))


class TestBackendFor(unittest.TestCase):
    def _model(self, backend: str) -> manifest.Model:
        return manifest.Model(
            alias="m", gguf=pathlib.Path("m.gguf"), backend=backend, mtp=False,
            sampling={}, mmproj=None, profiles={},
        )

    def test_override_wins(self):
        model = self._model("hip")
        self.assertEqual(manifest.backend_for(model, {"backend": "vulkan"}, "hip-kvmix"), "hip-kvmix")

    def test_profile_backend_wins_over_model(self):
        model = self._model("hip")
        self.assertEqual(manifest.backend_for(model, {"backend": "vulkan"}), "vulkan")

    def test_falls_back_to_model_backend(self):
        model = self._model("hip")
        self.assertEqual(manifest.backend_for(model, {}), "hip")


class TestUsesVision(unittest.TestCase):
    def _model(self, mmproj) -> manifest.Model:
        return manifest.Model(
            alias="m", gguf=pathlib.Path("m.gguf"), backend="hip", mtp=False,
            sampling={}, mmproj=mmproj, profiles={},
        )

    def test_no_mmproj_means_no_vision(self):
        model = self._model(None)
        self.assertFalse(manifest.uses_vision(model, {}))

    def test_mmproj_defaults_to_true(self):
        model = self._model(pathlib.Path("mmproj.gguf"))
        self.assertTrue(manifest.uses_vision(model, {}))

    def test_profile_can_disable_vision(self):
        model = self._model(pathlib.Path("mmproj.gguf"))
        self.assertFalse(manifest.uses_vision(model, {"vision": False}))


class TestValidate(unittest.TestCase):
    """Uses real (empty) temp files so gguf.exists()/mmproj.exists() checks pass."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.gguf = self.root / "model.gguf"
        self.gguf.write_bytes(b"")
        self.mmproj = self.root / "mmproj.gguf"
        self.mmproj.write_bytes(b"")
        self.m = manifest.Manifest(
            default_port=8080, default_flags=[], models_root=self.root,
            engines={}, models={}, allow_low_context=False,
        )

    def _model(self, mmproj=None, mtp=False) -> manifest.Model:
        return manifest.Model(
            alias="m", gguf=self.gguf, backend="hip", mtp=mtp, sampling={},
            mmproj=mmproj, profiles={},
        )

    def test_valid_profile_passes(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        manifest.validate(self.m, model, "p", profile, "hip")  # no raise

    def test_missing_gguf_raises(self):
        model = self._model()
        model.gguf = self.root / "missing.gguf"
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "hip")

    def test_missing_mmproj_raises_when_vision_used(self):
        model = self._model(mmproj=self.root / "missing-mmproj.gguf")
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "hip")

    def test_vision_false_skips_mmproj_check(self):
        model = self._model(mmproj=self.root / "missing-mmproj.gguf")
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"], "vision": False}
        manifest.validate(self.m, model, "p", profile, "hip")  # no raise

    def test_context_below_min_raises_by_default(self):
        model = self._model()
        profile = {"context": 4096, "kv": ["q8_0", "q8_0"]}
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.validate(self.m, model, "p", profile, "hip")
        self.assertIn("128K", str(ctx.exception))

    def test_context_below_min_allowed_with_flag(self):
        model = self._model()
        profile = {"context": 4096, "kv": ["q8_0", "q8_0"]}
        manifest.validate(self.m, model, "p", profile, "hip", allow_low_context=True)

    def test_invalid_kv_type_raises(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["bogus", "q8_0"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "hip")

    def test_hip_rejects_unsupported_kv_combo(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["q8_0", "q5_1"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "hip")

    def test_hip_kvmix_accepts_q8_q5_1(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["q8_0", "q5_1"]}
        manifest.validate(self.m, model, "p", profile, "hip-kvmix")  # no raise

    def test_avalon_accepts_q8_q4_and_rejects_q4_q8(self):
        model = self._model()
        manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["q8_0", "q4_0"]}, "avalon")
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["q4_0", "q8_0"]}, "avalon")

    def test_hip_kv_types_still_enforced_under_kvmix(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["q4_0", "q5_1"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "hip-kvmix")

    def test_vulkan_rejects_mixed_bf16(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["bf16", "q8_0"]}
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", profile, "vulkan")

    def test_vulkan_accepts_matching_bf16(self):
        model = self._model()
        profile = {"context": 131072, "kv": ["bf16", "bf16"]}
        manifest.validate(self.m, model, "p", profile, "vulkan")  # no raise

    def test_maya_accepts_its_kv_modes_only(self):
        model = self._model()
        manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["fp8", "fp8"]}, "maya")  # no raise
        manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["f16", "f16"]}, "maya")  # no raise
        for kv in (["q8_0", "q8_0"], ["fp8", "f16"]):
            with self.assertRaises(manifest.ManifestError):
                manifest.validate(self.m, model, "p", {"context": 131072, "kv": kv}, "maya")

    def test_nib_takes_one_kv_type_and_needs_mtp(self):
        model = self._model(mtp=True)
        manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["q8_0", "q8_0"]}, "nib")  # no raise
        for kv in (["q8_0", "q4_0"], ["f16", "f16"], ["fp8", "fp8"]):
            with self.assertRaises(manifest.ManifestError):
                manifest.validate(self.m, model, "p", {"context": 131072, "kv": kv}, "nib")
        with self.assertRaises(manifest.ManifestError):  # nib serve without --mtp dies at warm-up (2e16cf0)
            manifest.validate(self.m, self._model(mtp=False), "p", {"context": 131072, "kv": ["q8_0", "q8_0"]},
                              "nib")

    def test_fp8_kv_rejected_outside_maya(self):
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, self._model(), "p", {"context": 131072, "kv": ["fp8", "fp8"]}, "hip")

    def test_maya_rejects_vision(self):
        model = self._model(mmproj=self.mmproj)
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["fp8", "fp8"]}, "maya")
        manifest.validate(self.m, model, "p", {"context": 131072, "kv": ["fp8", "fp8"], "vision": False},
                          "maya")  # no raise


class TestBuildArgv(unittest.TestCase):
    def _manifest_and_model(self):
        m = manifest.Manifest(
            default_port=8080, default_flags=["-fa", "on"], models_root=pathlib.Path("/root"),
            engines={}, models={}, allow_low_context=False,
        )
        model = manifest.Model(
            alias="m", gguf=pathlib.Path("/root/m.gguf"), backend="hip", mtp=False,
            sampling={"temp": 0.7, "min_p": 0.0}, mmproj=None, profiles={},
        )
        return m, model

    def test_basic_argv_assembly(self):
        m, model = self._manifest_and_model()
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        argv = manifest.build_argv(m, model, profile)
        self.assertEqual(argv[:6], ["-m", str(model.gguf), "--port", "8080", "-c", "131072"])
        self.assertIn("-ctk", argv)
        self.assertIn("q8_0", argv)
        self.assertIn("--temp", argv)
        self.assertIn("0.7", argv)
        self.assertIn("--min-p", argv)
        self.assertNotIn("--top-p", argv)
        self.assertIn("-fa", argv)

    def test_spec_n_max_adds_mtp_flags(self):
        m, model = self._manifest_and_model()
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"], "spec_n_max": 2}
        argv = manifest.build_argv(m, model, profile)
        self.assertIn("--spec-type", argv)
        self.assertIn("draft-mtp", argv)
        self.assertIn("--spec-draft-n-max", argv)
        self.assertIn("2", argv)

    def test_spec_type_overrides_mtp_drafter_list(self):
        m, model = self._manifest_and_model()
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"], "spec_n_max": 3,
                   "spec_type": "draft-mtp,ngram-map-k4v"}
        argv = manifest.build_argv(m, model, profile)
        i = argv.index("--spec-type")
        self.assertEqual(argv[i:i + 4], ["--spec-type", "draft-mtp,ngram-map-k4v", "--spec-draft-n-max", "3"])

    def test_profile_flags_appended(self):
        m, model = self._manifest_and_model()
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"], "flags": ["--extra", "1"]}
        argv = manifest.build_argv(m, model, profile)
        self.assertEqual(argv[-2:], ["--extra", "1"])

    def test_mmproj_included_when_vision_used(self):
        m, model = self._manifest_and_model()
        model.mmproj = pathlib.Path("/root/mmproj.gguf")
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        argv = manifest.build_argv(m, model, profile)
        self.assertIn("--mmproj", argv)
        self.assertIn(str(model.mmproj), argv)


class TestServerExecutable(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)

    def test_unconfigured_backend_raises(self):
        m = manifest.Manifest(
            default_port=8080, default_flags=[], models_root=self.root,
            engines={}, models={}, allow_low_context=False,
        )
        with self.assertRaises(manifest.ManifestError):
            manifest.server_executable(m, "hip")

    def test_missing_binary_raises(self):
        engine_dir = self.root / "engine"
        engine_dir.mkdir()
        m = manifest.Manifest(
            default_port=8080, default_flags=[], models_root=self.root,
            engines={"hip": engine_dir}, models={}, allow_low_context=False,
        )
        with self.assertRaises(manifest.ManifestError):
            manifest.server_executable(m, "hip")

    def test_existing_binary_returns_path(self):
        engine_dir = self.root / "engine"
        engine_dir.mkdir()
        exe_name = "llama-server.exe" if manifest.IS_WINDOWS else "llama-server"
        (engine_dir / exe_name).write_bytes(b"")
        m = manifest.Manifest(
            default_port=8080, default_flags=[], models_root=self.root,
            engines={"hip": engine_dir}, models={}, allow_low_context=False,
        )
        self.assertEqual(manifest.server_executable(m, "hip"), engine_dir / exe_name)


class TestServerCommand(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.model = manifest.Model(
            alias="ink", gguf=self.root / "ink.gguf", backend="maya", mtp=False,
            sampling={"temp": 1.0, "min_p": 0.0}, mmproj=None, profiles={},
        )
        self.profile = {"context": 262144, "kv": ["fp8", "fp8"], "chunk": 2048,
                        "env": {"IK2_PAGED_KV": "1", "IK2_FLASH_WAVES": "8"}}

    def _maya_engine(self) -> pathlib.Path:
        engine = self.root / "maya"
        (engine / "docs" / "inkling2-mini").mkdir(parents=True)
        (engine / "docs" / "inkling2-mini" / "ik2-mini-gfx1100.json").write_text(
            '{"backend": "hip", "exe": "build-ik2/maya-ik2", "args": ["--model", "x.gguf"],'
            ' "env": {"IK2_KV": "f16", "IK2_FLASH_WAVES": "4", "IK2_HOST": "mmap"},'
            ' "tokenizer": "ik2/tokenizer", "reasoning_effort": "medium", "model_name": "inkling-2-mini"}')
        (engine / ".venv" / "bin").mkdir(parents=True)
        (engine / ".venv" / "bin" / "python").write_bytes(b"")
        return engine

    def _manifest(self, engines, hip_runtime_lib=None) -> manifest.Manifest:
        return manifest.Manifest(default_port=8080, default_flags=[], models_root=self.root,
                                 engines=engines, models={}, allow_low_context=False,
                                 hip_runtime_lib=hip_runtime_lib)

    def _nib_engine(self) -> pathlib.Path:
        engine = self.root / "nib"
        (engine / "build").mkdir(parents=True)
        (engine / "build" / "nib").write_bytes(b"")
        return engine

    def _nib_model(self) -> manifest.Model:
        return manifest.Model(alias="ink", gguf=self.root / "pack" / "ink.gguf", backend="nib", mtp=True,
                              sampling={"temp": 0.6, "min_p": 0.0},
                              mmproj=self.root / "pack" / "mm.gguf", profiles={})

    def _arch_hip_lib(self) -> pathlib.Path:
        lib = self.root / "rocm-arch" / "lib" / "libamdhip64.so.7.16.0-0000000"
        lib.parent.mkdir(parents=True)
        lib.write_bytes(b"")
        (lib.parent / "libamdhip64.so.7").symlink_to(lib.name)  # the soname nib's loader asks for
        return lib

    def _nib_profile(self) -> dict:
        return {"context": 262144, "kv": ["q8_0", "q8_0"], "sparse_pages": 224}

    def test_maya_writes_config_from_preset_and_profile(self):
        engine = self._maya_engine()
        cmd, cwd = manifest.server_command(self._manifest({"maya": engine}), self.model, self.profile,
                                           "maya", self.root / "out")
        cfg_path = self.root / "out" / "ink.maya.json"
        self.assertEqual(cmd, [str(engine / ".venv" / "bin" / "python"), "serve/server.py", "--engine", "maya",
                               "--config", str(cfg_path), "--port", "8080", "--tokenizer", "ik2/tokenizer"])
        self.assertEqual(cwd, engine)
        cfg = __import__("json").loads(cfg_path.read_text())
        self.assertEqual(cfg["args"], ["--model", str(self.model.gguf), "--max-context", "262144",
                                       "--chunk", "2048"])
        self.assertEqual(cfg["env"], {"IK2_KV": "fp8", "IK2_FLASH_WAVES": "8", "IK2_HOST": "mmap",
                                      "IK2_PAGED_KV": "1"})
        self.assertEqual(cfg["sampling"], {"temperature": 1.0, "min_p": 0.0})
        self.assertEqual(cfg["cwd"], str(engine))
        self.assertEqual(cfg["exe"], "build-ik2/maya-ik2")
        self.assertNotIn("reasoning_effort", cfg)  # the vendor default, as on llama-server

    def test_maya_missing_engine_or_venv_raises(self):
        with self.assertRaises(manifest.ManifestError):
            manifest.server_command(self._manifest({}), self.model, self.profile, "maya", self.root / "out")
        engine = self._maya_engine()
        (engine / ".venv" / "bin" / "python").unlink()
        with self.assertRaises(manifest.ManifestError):
            manifest.server_command(self._manifest({"maya": engine}), self.model, self.profile, "maya",
                                    self.root / "out")

    def test_nib_command_from_model_and_profile(self):
        engine = self.root / "nib"
        (engine / "build").mkdir(parents=True)
        (engine / "build" / "nib").write_bytes(b"")
        model = manifest.Model(alias="ink", gguf=self.root / "pack" / "ink.gguf", backend="nib", mtp=True,
                               sampling={"temp": 0.6, "top_p": 0.95, "top_k": 256, "min_p": 0.0},
                               mmproj=self.root / "pack" / "mm.gguf", profiles={})
        profile = {"context": 262144, "kv": ["q8_0", "q8_0"], "sparse_pages": 224}
        cmd, cwd = manifest.server_command(self._manifest({"nib": engine}), model, profile, "nib", self.root / "out")
        self.assertEqual(cmd, [str(engine / "build" / "nib"), "serve", "-m", str(model.gguf),
                               "--mtp", str(self.root / "pack" / "mtp.safetensors"),
                               "--mmproj", str(model.mmproj), "--slots", "1", "-c", "262144",
                               "--kv-type", "q8_0", "--sparse-pages", "224",
                               "--default-temp", "0.6", "--default-top-p", "0.95",
                               "--default-top-k", "256", "--default-min-p", "0.0",
                               "--host", "127.0.0.1", "--port", "8080"])
        self.assertEqual(cwd, engine)
        cmd, _ = manifest.server_command(self._manifest({"nib": engine}), model,
                                         {**profile, "vision": False, "sparse_pages": 0}, "nib", self.root / "out")
        self.assertIn("--no-vision", cmd)
        self.assertEqual(cmd[cmd.index("--sparse-pages") + 1], "0")
        cmd, _ = manifest.server_command(self._manifest({"nib": engine}), model,
                                         {**profile, "reasoning_budget": 4096}, "nib", self.root / "out")
        self.assertEqual(cmd[-6:], ["--reasoning-budget", "4096", "--host", "127.0.0.1", "--port", "8080"])
        cmd, _ = manifest.server_command(self._manifest({"nib": engine}), model, {**profile, "ubatch": 1024}, "nib", self.root / "out")
        self.assertEqual(cmd[cmd.index("--ubatch") + 1], "1024")
        self.assertNotIn("--ubatch", manifest.server_command(self._manifest({"nib": engine}), model, profile, "nib", self.root / "out")[0])
        with self.assertRaises(manifest.ManifestError):
            manifest.server_command(self._manifest({}), model, profile, "nib", self.root / "out")

    def test_nib_command_prepends_the_arch_hip_runtime_dir(self):
        engine = self._nib_engine()
        model, profile = self._nib_model(), self._nib_profile()
        lib = self._arch_hip_lib()
        plain, cwd = manifest.server_command(self._manifest({"nib": engine}), model, profile, "nib",
                                             self.root / "out")
        cmd, cwd_with = manifest.server_command(self._manifest({"nib": engine}, hip_runtime_lib=lib), model,
                                                profile, "nib", self.root / "out")
        # LD_LIBRARY_PATH takes the directory of the runtime file, then the system ROCm stack.
        self.assertEqual(cmd, ["env", f"LD_LIBRARY_PATH={lib.parent}:/opt/rocm/lib"] + plain)
        self.assertEqual(cmd[2:], plain)  # nothing else about the nib command changes
        self.assertEqual(cwd_with, cwd)

    def test_nib_relative_hip_runtime_lib_goes_on_the_path_as_absolute(self):
        # nib runs with cwd = the engine checkout, so a relative directory would miss the validated runtime
        lib = self._arch_hip_lib()
        old = os.getcwd()
        os.chdir(lib.parent.parent)
        try:
            rel = pathlib.Path(lib.parent.name) / lib.name
            cmd, _ = manifest.server_command(self._manifest({"nib": self._nib_engine()}, hip_runtime_lib=rel),
                                             self._nib_model(), self._nib_profile(), "nib", self.root / "out")
        finally:
            os.chdir(old)
        self.assertEqual(cmd[1], f"LD_LIBRARY_PATH={lib.parent.resolve()}:/opt/rocm/lib")

    def test_nib_command_without_hip_runtime_lib_gets_no_env_prefix(self):
        # The full argv without [build] hip_runtime_lib is pinned in
        # test_nib_command_from_model_and_profile; this only checks the prefix is absent.
        engine = self._nib_engine()
        cmd, _ = manifest.server_command(self._manifest({"nib": engine}), self._nib_model(),
                                         self._nib_profile(), "nib", self.root / "out")
        self.assertEqual(cmd[0], str(engine / "build" / "nib"))
        self.assertNotIn("env", cmd)

    def test_amd_engine_validation_and_command(self):
        engine = self.root / "amd-engine"
        engine.mkdir()
        (engine / "amd-engine-server").write_bytes(b"")
        (engine / "draft_vocab_es_q4x.u32").write_bytes(b"")
        model = manifest.Model(
            alias="qwen4", gguf=self.root / "q4.gguf", backend="amd-engine", mtp=True,
            sampling={"temp": 1.0, "top_k": 20}, mmproj=self.root / "mm.gguf", profiles={},
        )
        model.gguf.write_bytes(b"")
        model.mmproj.write_bytes(b"")
        profile = {
            "context": 360448, "kv": ["q8_0", "q8_0"], "spec_n_max": 3,
            "margins": "0.5,1,2", "suffix": "hybrid:12", "prefix_cache_mb": 6144,
            "draft_vocab": "draft_vocab_es_q4x.u32", "vision_reserve": 2560,
            "env": {"PF_MAX_TOK": "2048", "AMD_ENGINE_ADAPT_MTP": "1"},
        }
        m = self._manifest({"amd-engine": engine})
        manifest.validate(m, model, "360k", profile, "amd-engine")
        cmd, cwd = manifest.server_command(m, model, profile, "amd-engine", self.root / "out")
        self.assertEqual(cwd, engine)
        self.assertEqual(cmd[:3], ["env", "PF_MAX_TOK=2048", "AMD_ENGINE_ADAPT_MTP=1"])
        self.assertIn("--ctx", cmd)
        self.assertEqual(cmd[cmd.index("--ctx") + 1], "360448")
        self.assertEqual(cmd[cmd.index("--kv") + 1], "q8")
        self.assertEqual(cmd[cmd.index("--draft-vocab") + 1], str(engine / "draft_vocab_es_q4x.u32"))
        self.assertEqual(cmd[cmd.index("--vision-reserve") + 1], "2560")
        self.assertEqual(cmd[cmd.index("--alias") + 1], "local-360k")
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(m, model, "bad-kv", {**profile, "kv": ["q8_0", "q4_0"]}, "amd-engine")
        with self.assertRaises(manifest.ManifestError):
            manifest.validate(m, model, "bad-ctx", {**profile, "context": 300000}, "amd-engine")

    def test_nib_missing_hip_runtime_lib_fails_closed(self):
        engine = self._nib_engine()
        missing = self.root / "rocm-arch" / "lib" / "libamdhip64.so.7.16.0-0000000"
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.server_command(self._manifest({"nib": engine}, hip_runtime_lib=missing),
                                    self._nib_model(), self._nib_profile(), "nib", self.root / "out")
        self.assertIn(str(missing), str(ctx.exception))

    def test_nib_hip_runtime_lib_without_soname_link_is_rejected(self):
        # without libamdhip64.so.7 next to the file the loader silently falls back to /opt/rocm/lib
        engine = self._nib_engine()
        lib = self.root / "rocm-arch" / "lib" / "libamdhip64.so.7.16.0-0000000"
        lib.parent.mkdir(parents=True)
        lib.write_bytes(b"")
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.server_command(self._manifest({"nib": engine}, hip_runtime_lib=lib),
                                    self._nib_model(), self._nib_profile(), "nib", self.root / "out")
        self.assertIn("libamdhip64.so.7", str(ctx.exception))

    def test_nib_hip_runtime_lib_directory_is_rejected(self):
        # a folder would put its parent on LD_LIBRARY_PATH and silently fall back to the crashing runtime
        engine = self._nib_engine()
        directory = self.root / "rocm-arch" / "lib"
        directory.mkdir(parents=True)
        with self.assertRaises(manifest.ManifestError) as ctx:
            manifest.server_command(self._manifest({"nib": engine}, hip_runtime_lib=directory),
                                    self._nib_model(), self._nib_profile(), "nib", self.root / "out")
        self.assertIn(str(directory), str(ctx.exception))

    def test_llama_and_maya_commands_ignore_hip_runtime_lib(self):
        # llama.cpp engines get the runtime from build_engine.py's per-engine symlink instead.
        lib = self._arch_hip_lib()
        engine = self.root / "engine"
        engine.mkdir()
        exe = engine / ("llama-server.exe" if manifest.IS_WINDOWS else "llama-server")
        exe.write_bytes(b"")
        llama_profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        for backend in ("hip", "hip-kvmix"):
            plain, _ = manifest.server_command(self._manifest({backend: engine}), self.model,
                                               llama_profile, backend, self.root / "out")
            cmd, _ = manifest.server_command(self._manifest({backend: engine}, hip_runtime_lib=lib),
                                             self.model, llama_profile, backend, self.root / "out")
            self.assertEqual(cmd, plain)
            self.assertEqual(cmd[0], str(exe))
        maya = self._maya_engine()
        plain, _ = manifest.server_command(self._manifest({"maya": maya}), self.model, self.profile,
                                           "maya", self.root / "out")
        cmd, _ = manifest.server_command(self._manifest({"maya": maya}, hip_runtime_lib=lib), self.model,
                                         self.profile, "maya", self.root / "out")
        self.assertEqual(cmd, plain)
        self.assertNotIn("env", cmd)

    def test_llama_backend_is_binary_plus_build_argv(self):
        engine = self.root / "engine"
        engine.mkdir()
        exe = engine / ("llama-server.exe" if manifest.IS_WINDOWS else "llama-server")
        exe.write_bytes(b"")
        m = self._manifest({"hip": engine})
        profile = {"context": 131072, "kv": ["q8_0", "q8_0"]}
        cmd, cwd = manifest.server_command(m, self.model, profile, "hip", self.root / "out")
        self.assertEqual(cmd, [str(exe)] + manifest.build_argv(m, self.model, profile))
        self.assertEqual(cwd, engine)
        self.assertFalse((self.root / "out").exists())


class TestGpuDevice(unittest.TestCase):
    def _card(self, drm: pathlib.Path, name: str, total: str | None) -> pathlib.Path:
        dev = drm / name / "device"
        dev.mkdir(parents=True)
        if total is not None:
            (dev / "mem_info_vram_total").write_text(total)
        return dev

    def test_picks_card_with_most_vram_not_lowest_index(self):
        with tempfile.TemporaryDirectory() as tmp:
            drm = pathlib.Path(tmp)
            self._card(drm, "card0", "536870912\n")  # iGPU carve-out
            self._card(drm, "card1", "25753026560\n")
            self._card(drm, "card2", "garbage")  # unreadable total is skipped
            self._card(drm, "card3", None)  # no VRAM counters (not amdgpu)
            self.assertEqual(manifest.gpu_device(drm), drm / "card1" / "device")

    def test_returns_none_without_a_device(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(manifest.gpu_device(pathlib.Path(tmp)))
            self.assertIsNone(manifest.gpu_device(pathlib.Path(tmp) / "missing"))



class TestRealModelsToml(unittest.TestCase):
    """The real models.toml, loaded and schema-validated without touching real GGUF
    files: pathlib.Path.exists is stubbed so this never needs actual weights or a GPU."""

    def test_real_manifest_loads_and_validates(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            # as_posix(): avoid a Windows backslash being read as a TOML escape sequence.
            root_posix = root.as_posix()
            local_path = _write(
                root / "local.toml",
                f'models_root = "{root_posix}"\n\n'
                "[engines]\n"
                f'vulkan = "{root_posix}/vulkan"\n'
                f'hip = "{root_posix}/hip"\n'
                f'hip-kvmix = "{root_posix}/hip-kvmix"\n',
            )
            with mock.patch.object(pathlib.Path, "exists", return_value=True):
                # Pass the repo's models.toml explicitly: manifest.load() falls back to the
                # MODELS_MANIFEST env var when no path is given, which would make this test
                # depend on whatever the environment happens to have set.
                m = manifest.load(manifest=REPO_ROOT / "models.toml", local=local_path)
                self.assertTrue(m.models, "real models.toml should declare at least one model")
                for alias, model in m.models.items():
                    for profile_name, profile in model.profiles.items():
                        backend = manifest.backend_for(model, profile)
                        manifest.validate(
                            m, model, profile_name, profile, backend,
                            allow_low_context=m.allow_low_context,
                        )


if __name__ == "__main__":
    unittest.main()
