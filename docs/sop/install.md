# SOP: RX 7900 XTX install and initial setup

Canonical step list, for both a Linux-only machine and a Windows dual-boot setup. See
`docs/hardware/gpu-7900xtx.md` for the background detail and sources behind each step (specs,
driver notes, the P-state bug, the NTFS mount caveats).

**Linux: the shortest path is the [README quick start](../../README.md#quick-start); this SOP is the
full driver checklist.** Windows notes are in [`../hardware/windows.md`](../hardware/windows.md).

## Windows (if dual-booting)

1. Uninstall the NVIDIA driver from "Apps & features" and reboot, before installing the AMD card.
2. Install the AMD driver: **PRO** if you'll use the HIP SDK (the SDK installer installs it), or
   plain Adrenalin if only using Vulkan for now.
3. Verify Vulkan: `vulkaninfo --summary` must list the RX 7900 XTX.
4. If installing the HIP SDK: verify with `hipInfo` that it detects `gfx1100`, and that
   `amdhip64.dll`/`hipblas.dll`/`rocblas.dll` are on PATH.
5. Disable Fast Startup (Control Panel → Power Options) before using Linux in dual boot — needed
   for Linux to mount a shared Windows partition without corruption.

## Linux

1. Confirm the kernel build (rolling vs. LTS) depending on whether the P-state bug described in
   `docs/hardware/gpu-7900xtx.md` §3 still reproduces that day — try both if in doubt, checking with
   `rocm-smi --showclocks` under real compute load.
2. Uninstall NVIDIA packages (`nvidia`, `nvidia-utils`, `nvidia-settings`, `lib32-nvidia-utils`),
   confirm `nvidia-drm.ko` isn't loading, regenerate the initramfs.
3. Install `vulkan-radeon` + `lib32-vulkan-radeon`; confirm **no** `amdvlk` in parallel.
4. Install `rocm-hip-runtime rocminfo rocm-smi-lib` if using HIP on Linux.
5. Add the user to the `render` and `video` groups, re-login.
6. Verify: `vulkaninfo --summary` lists the 7900 XTX; `rocminfo | grep "Marketing Name"` returns the
   GPU name; `amdgpu_top`/`rocm-smi` show clocks ramping under load (this is where the P-state bug
   would show up if still present).
7. Mount a shared Windows partition read-only via `ntfs3` (fstab line in
   `docs/hardware/gpu-7900xtx.md` §4) **after** confirming Windows shut down cleanly (no Fast
   Startup/hibernation) at least once.

## First smoke test (once a Vulkan or HIP binary is installed)

1. Copy `local.example.toml` to `local.toml` if it doesn't exist yet, and set the real engine path
   for the backend you have under `[engines]`.
2. Run the smoke test for your configured model/profile (for example the default, which needs the Avalon
   build):
   ```
   python3 scripts/smoke.py qwen4-sc117-avalon --profile 262k
   ```
   Without an Avalon engine, smoke the rollback setup instead:
   `python3 scripts/smoke.py inkling2-mini-huihui-nib --profile 262k-nib`.
3. If it answers with real content and tok/s, the install is verified — see `docs/STATUS.md` for
   the current setups and headline numbers.

## How to verify

- Each section's verification step (`vulkaninfo`, `hipInfo`, `rocminfo`) gives the expected result
  before moving to the next.
- `python3 scripts/check-sync.py` stops warning "no engine" for the backend you just installed.
- The final smoke test returns `OK` or `OK*` (not `FAILED`).

## Known errors

- **CachyOS/rolling-kernel Linux loses tok/s abnormally**: try the LTS kernel first (known P-state
  bug on some rolling kernel builds, `docs/hardware/gpu-7900xtx.md` §3).
- **Linux can't see the Windows NTFS partition, or it looks corrupted**: check that Fast Startup is
  really disabled (not just hibernation) and that Windows shut down cleanly before mounting from
  Linux.
- **Every HIP engine dies at start with SIGSEGV in `libamdhip64.so.7` (CachyOS, ROCm 10.1)**: CachyOS
  builds `hip-runtime-amd` 10.1 with `-march=x86-64-v3`, which exposes an upstream HIP alignment bug
  (aligned AVX store `vmovdqa %ymm` on a 16-byte-aligned object, inside `hipMemsetAsync` /
  `hipStreamCreateWithFlags`). Rebuilding the engine does not help. Fix without root: unpack Arch's
  generic package and symlink its library into each engine folder (`libggml-hip.so` has `RUNPATH`
  `$ORIGIN`, so it wins over `/opt/rocm/lib`):
  ```
  curl -LO https://fastly.mirror.pkgbuild.com/extra/os/x86_64/hip-runtime-amd-10.1-2-x86_64.pkg.tar.zst
  mkdir -p pkg && bsdtar -xf hip-runtime-amd-10.1-2-x86_64.pkg.tar.zst -C pkg
  ln -sfn "$PWD/pkg/opt/rocm/lib/libamdhip64.so.7.16.0-0000000" <engine-folder>/libamdhip64.so.7
  ldd <engine-folder>/libggml-hip.so | grep amdhip   # must point into the engine folder
  ```
  Or system-wide: `sudo pacman -S extra/hip-runtime-amd` plus `IgnorePkg = hip-runtime-amd`. `nib` needs no
  symlink: with `[build] hip_runtime_lib` set, `launch.py` starts `build/nib` as `env
  LD_LIBRARY_PATH=<folder of that file>:/opt/rocm/lib` since 2026-11-29 (5/10 starts on the CachyOS
  runtime vs. 10/10 on Arch's: [start A/B](../../results/20261129-inkling-engines/README.md)). Remove the
  symlink once CachyOS ships a fixed build (upstream fix: ROCm/rocm-systems PR #16099). Sources: Strata
  issue #6513, CachyOS-PKGBUILDS #2143, ROCm/rocm-systems #14003. Seen here 2026-11-22
  ([DECISIONS](../DECISIONS.md)).
- **Side-by-side ROCm 10.2 (`therock-dist`) breaks GPU init if `libamdhip64.so.7` is symlinked into the engine folder**:
  `rocm-10.2/lib/libamdhip64.so.7` resolves `librocm_kpack.so.0` via `$ORIGIN`. Copying the ROCm 10.1
  symlink workaround above into a ROCm 10.2 engine folder breaks GPU initialization and falls back to
  CPU. Leave `libamdhip64.so.7` un-symlinked so `libggml-hip.so` loads the ROCm 10.2 runtime cleanly
  (`FLASH_ATTN_EXT` 22/22 PASS, verified 2026-12-07).
- **HIP builds without rocblas/hipblas DLLs**: check the PATH before assuming the whole config is
  broken.
