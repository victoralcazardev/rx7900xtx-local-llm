# Strata on gfx1100: how it uses memory and what to tune (retired 2026-12-09)

Strata left this setup on 2026-12-09; this guide is kept as history in
[`../archive/strata-2026.md`](../archive/strata-2026.md). Durable lessons: the expert file tier must fit the host page
cache, not just RAM; RAM, not VRAM, is the limit on this host; shrinking the KV does not free VRAM for the desktop
because the expert cache takes it, but every MiB it saves is one more expert slot. Each heading below is a pointer,
so the anchors other files use keep resolving.

## Current conclusion

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#current-conclusion).

## How the expert tiers work

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#how-the-expert-tiers-work).

## The PR #3665 recipe (community-measured on a 7900 XTX, 30 GB)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#the-pr-3665-recipe-community-measured-on-a-7900-xtx-30-gb).

## Other switches worth an arm

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#other-switches-worth-an-arm).

## KV cache as a speed lever

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#kv-cache-as-a-speed-lever).

## Next round (when a new set or engine ships)

Moved to [`../archive/strata-2026.md`](../archive/strata-2026.md#next-round-when-a-new-set-or-engine-ships).
