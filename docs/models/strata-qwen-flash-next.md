# Qwen3.8-Flash-Next via Strata (retired 2026-12-09)

Strata left this setup on 2026-12-09: on 32 GiB no full-expert set decoded above the 15 tok/s floor without SSD
reads except ISTA IQ2_XS (59-65 tok/s warm short, 36.7 at 240K), which failed the coding suite. Its scripts and bench
adapter went with it. Full record, tuning guide and procedure:
[`../archive/strata-2026.md`](../archive/strata-2026.md). Durable lessons: the expert file tier must fit the host page
cache, not just RAM; free disk is the first gate, before RAM or VRAM; every model file lives on the NVMe, never the
HDD.

Each heading below is a pointer, so the anchors other files use keep resolving.

## Current state (2026-11-05)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#current-state-2026-11-05).

## Credits and upstream

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#credits-and-upstream).

## What Strata is

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#what-strata-is).

## Upstream claims vs. upstream evidence

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#upstream-claims-vs-upstream-evidence).

## Fit on a 24 GB RX 7900 XTX with 32 GiB RAM (31.25 GiB usable)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#fit-on-a-24-gb-rx-7900-xtx-with-32-gib-ram-3125-gib-usable).

## Alternative without Strata: plain llama.cpp

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#alternative-without-strata-plain-llamacpp).

## Relevance to the current Qwen3.8-27B profile

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#relevance-to-the-current-qwen38-27b-profile).

## Decision criterion for an on-hardware trial

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#decision-criterion-for-an-on-hardware-trial).

## Current state (2026-10-30)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#current-state-2026-10-30).

## Parked state (2026-10-21, ended 2026-10-24)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#parked-state-2026-10-21-ended-2026-10-24).

## Review 2026-10-06: v0.1.40 and the xyzzing gfx1100 fork

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-10-06-v0140-and-the-xyzzing-gfx1100-fork).

## Review 2026-10-08: releases, AMD notes, and RAM budget

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-10-08-releases-amd-notes-and-ram-budget).

## First run 2026-10-15: v0.1.44.1, Coder IQ1_M

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#first-run-2026-10-15-v01441-coder-iq1_m).

## Next iteration (goal: the longest context that keeps quality)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#next-iteration-goal-the-longest-context-that-keeps-quality).

## Tuning plan 2026-10-16 (not run)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#tuning-plan-2026-10-16-not-run).

## Review 2026-10-24: v0.2.4.2, the 2026-10-19 Coder and the 27B

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-10-24-v0242-the-2026-10-19-coder-and-the-27b).

## Review 2026-10-30: a community Windows IQ3_XXS run config

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-10-30-a-community-windows-iq3_xxs-run-config).

## Fit check 2026-10-30: IQ2_XS and IQ3_XXS without SSD reads

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#fit-check-2026-10-30-iq2_xs-and-iq3_xxs-without-ssd-reads).

## IQ2_XS on v0.2.8 (2026-10-30)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#iq2_xs-on-v028-2026-10-30).

## Quality gates 2026-10-30/31

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#quality-gates-2026-10-3031).

## Review 2026-10-31: the xyzzing gfx1100 fork's `refresh-0145` branch

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-10-31-the-xyzzing-gfx1100-forks-refresh-0145-branch).

## Unsloth UD-IQ2_XS on v0.2.11 (2026-11-05)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#unsloth-ud-iq2_xs-on-v0211-2026-11-05).

## Review 2026-11-14: abliterated Flash-Next GGUFs (control vector vs. weight transplant)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-11-14-abliterated-flash-next-ggufs-control-vector-vs-weight-transplant).

## Review 2026-11-20: resident mode on 32 GB RAM (v0.2.17)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-11-20-resident-mode-on-32-gb-ram-v0217).

## Review 2026-11-22: v0.2.18 and v0.2.19

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#review-2026-11-22-v0218-and-v0219).

## 2026-11-22: SC117 on v0.2.19, measured below the floor

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#2026-11-22-sc117-on-v0219-measured-below-the-floor).
