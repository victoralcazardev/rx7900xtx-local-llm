// Pure layout of pi-local's one-line session bar (session-bar.ts): which segments, in which theme
// role, and which ones drop first when the terminal is narrow. It returns [role, text] pieces; the
// caller paints them with theme.fg, so this file never touches ANSI.
//
// No imports on purpose: the tests run it with `node` (type stripping), and session-bar.ts
// loads it through jiti. The directory has no index file, so pi's extension discovery skips it.
//
// Look: Gentle Shell's brand + ⟡ separator, omp's icons (⑂ ⬢ ◫) and a context gauge that fills
// toward the compaction point, not toward the full window: a full gauge means "compacts now".

export type Piece = [role: string, text: string];

export interface BarState {
	cwd: string;
	branch?: string | null;
	session?: string;
	model?: string;
	thinking?: string;
	percent?: number; // context used, 0-100 of the window
	tokens?: number;
	window?: number;
	compactAt?: number; // percent of the window where auto-compaction fires
	cost?: number;
	statuses?: string[];
}

const SEP: Piece = ["dim", " ⟡ "];
const GAUGE_CELLS = 8;

export function fmtTokens(n: number): string {
	if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
	if (n >= 1_000) return `${Math.round(n / 1_000)}k`;
	return String(n);
}

// shortcut: counts code points, so wide CJK/emoji in a session name may overflow by a cell; the caller
// still truncates to the width, upgrade to pi-tui visibleWidth if that ever shows.
const width = (pieces: Piece[]) => pieces.reduce((n, [, t]) => n + [...t].length, 0);

function contextSegment(s: BarState): Piece[] {
	if (s.percent == null || !s.window) return [["muted", "◫ ctx –"]];
	const limit = s.compactAt && s.compactAt > 0 ? s.compactAt : 100;
	const fill = Math.min(1, s.percent / limit);
	const cells = Math.round(fill * GAUGE_CELLS);
	const role = fill < 0.6 ? "success" : fill < 0.9 ? "warning" : "error";
	const tokens = s.tokens != null ? ` ${fmtTokens(s.tokens)}/${fmtTokens(s.window)}` : "";
	return [
		["muted", "◫ "],
		[role, "━".repeat(cells)],
		["borderMuted", "─".repeat(GAUGE_CELLS - cells)],
		["text", ` ${Math.round(s.percent)}%`],
		["dim", tokens],
	];
}

export function layoutBar(s: BarState, cols: number): Piece[] {
	const home = s.cwd.split("/").pop() || s.cwd;
	// Each segment: pieces, short form (or null), drop rank (higher drops first).
	const segs: { full: Piece[]; short: Piece[] | null; rank: number }[] = [
		{ full: [["accent", "✦ pi local"]], short: [["accent", "✦"]], rank: 3 },
		{
			full: [["muted", s.cwd], ...(s.branch ? ([["dim", " ⑂ "], ["text", s.branch]] as Piece[]) : [])],
			short: [["muted", home]],
			rank: 2,
		},
	];
	if (s.model) {
		const level = s.thinking && s.thinking !== "off" ? s.thinking : undefined;
		const role = level ? `thinking${level[0].toUpperCase()}${level.slice(1)}` : "dim";
		segs.push({
			full: [["muted", "⬢ "], ["text", s.model], ...(level ? ([["dim", " · "], [role, level]] as Piece[]) : [])],
			short: [["text", s.model]],
			rank: 1,
		});
	}
	segs.push({ full: contextSegment(s), short: null, rank: 0 });
	if (s.cost && s.cost > 0) segs.push({ full: [["warning", `$${s.cost.toFixed(s.cost < 0.01 ? 4 : 2)}`]], short: null, rank: 4 });
	for (const st of s.statuses ?? []) segs.push({ full: [["muted", st]], short: null, rank: 5 });

	const join = (list: (Piece[] | null)[]) =>
		list.filter((p): p is Piece[] => p !== null).flatMap((p, i) => (i ? [SEP, ...p] : p));
	const current: (Piece[] | null)[] = segs.map((x) => x.full);
	const fits = () => width([[" ", " "], ...join(current)]) <= cols;
	// Shrink first (path → folder name, brand → glyph), then drop the least useful segment.
	for (const rank of [2, 3, 1]) {
		if (fits()) break;
		const i = segs.findIndex((x) => x.rank === rank);
		if (i >= 0 && segs[i].short) current[i] = segs[i].short!;
	}
	for (const rank of [5, 4, 3, 2, 1]) {
		for (let i = segs.length - 1; i >= 0 && !fits(); i--) if (segs[i].rank === rank) current[i] = null;
	}
	const left: Piece[] = [[" ", " "], ...join(current)];
	if (s.session) {
		const gap = cols - width(left) - [...s.session].length - 1;
		if (gap >= 2) return [...left, [" ", " ".repeat(gap)], ["dim", s.session], [" ", " "]];
	}
	return left;
}
