# SOP: Strata with Qwen3.8-Flash-Next (retired 2026-12-09)

Strata left this setup on 2026-12-09, and `scripts/strata.py` and `bench/strata_longctx_quality.py` were deleted with
it. The install procedure, the NVMe rule, the `GPU_PINNED_MIN_XFER_SIZE` stall and the run-config pitfalls are kept
as history in [`../archive/strata-2026.md`](../archive/strata-2026.md). Durable lessons: free disk is the first gate,
before RAM or VRAM; the expert file tier must fit the host page cache, not just RAM; every model file lives on the
NVMe, never the HDD.
