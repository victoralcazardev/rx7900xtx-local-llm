#!/usr/bin/env python3
"""Write the Project Maya and tintero arm configs of this round next to this script.

pmaya-setup is what `maya.py --setup` writes for one 24 GB AMD card (write_config_ik2: --max-context,
--draft <drafter> --drafting auto, IK2_KV=fp8); the other arms change one thing each.
usage: make_configs.py <models_root> <dir of the hip_runtime_lib>
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
M = pathlib.Path(sys.argv[1])
ML = M / "Inkling-2-Mini-Maya-L"
BASE = dict(backend="hip", tokenizer="ik2/tokenizer", reasoning_effort="medium", model_name="inkling-2-mini")


def write(name, exe, args, env):
    # The build venv has no gfx1100 Tensile files: run on /opt/rocm 10.1 with the rebuilt HIP runtime of
    # local.toml [build] hip_runtime_lib first (the packaged libamdhip64 segfaults in hipStreamCreate here).
    env = dict(env, LD_LIBRARY_PATH=f"{sys.argv[2]}:/opt/rocm/lib")
    log = str(pathlib.Path.home() / f"IA/rx7900xtx-local-llm/_tmp/r1129/engine-{name}.log")
    (HERE / f"{name}.json").write_text(json.dumps(dict(BASE, exe=exe, args=args, env=env, log=log), indent=1) + "\n")


maya = ["--model", str(ML / "Inkling-2-Mini-Maya-L-NVFP4.gguf"), "--max-context", "262144"]
dspark = ["--draft", str(ML / "dspark-Inkling-2-Mini-Q8_0.gguf")]
write("pmaya-setup", "build-hip/maya-ik2", maya + dspark + ["--drafting", "auto"], {"IK2_KV": "fp8"})
write("pmaya-on", "build-hip/maya-ik2", maya + dspark + ["--drafting", "on"], {"IK2_KV": "fp8"})
write("pmaya-rdna", "build-hip/maya-ik2", maya + dspark + ["--drafting", "on"], {"IK2_KV": "fp8", "IK2_ATTN_RDNA": "1"})
write("pmaya-off", "build-hip/maya-ik2", maya + ["--drafting", "off"], {"IK2_KV": "fp8", "IK2_ATTN_RDNA": "1"})

# tintero v0.2.1: its gfx1100 MTP preset (docs/inkling2-mini/ik2-mini-gfx1100-mtp.json) with our files swapped in.
preset = json.loads((pathlib.Path.home() / "IA/Motores/src/tintero-v021/docs/inkling2-mini/ik2-mini-gfx1100-mtp.json")
                    .read_text())
for name, model in (("tintero-mtp-mayal", ML / "Inkling-2-Mini-Maya-L-NVFP4.gguf"),
                    ("tintero-mtp-abiray", M / "Inkling-2-Mini-Uncensored-Abiray-q8dense"
                     / "Inkling-2-Mini-Uncensored-IQ4_NL-q8dense.gguf")):
    a = list(preset["args"])
    a[a.index("--model") + 1] = str(model)
    a[a.index("--draft") + 1] = str(M / "Inkling-2-Mini-Nib-Pack" / "mtp.safetensors")
    write(name, preset["exe"], a, preset["env"])
