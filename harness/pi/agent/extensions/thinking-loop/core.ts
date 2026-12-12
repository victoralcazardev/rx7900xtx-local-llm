// Pure core of the thinking-loop detector (no imports; node runs it with type stripping). Incremental over
// the thinking text of one assistant message: splits into sentences (on ". " "! " "? " and newlines, so file names and paths stay whole), normalizes them
// (case, punctuation, spacing), counts those of >= MIN_WORDS words, and fires once when one reaches REPEATS
// while the block is at least MIN_CHARS long. Work per delta is proportional to the delta, never a rescan.
// 4 / 3000: replay over 383 real turns fired 37 (33 heavy loops, 2 doubtful) vs 57 (8 doubtful) at 3 / 1500.
export const REPEATS = 4, MIN_CHARS = 3000, MIN_WORDS = 4;

export type Hit = { sentence: string; count: number };

const normalize = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();

export function createDetector() {
	let counts = new Map<string, number>(), tail = "", chars = 0, pending: Hit | null = null, fired = false;
	return {
		reset() { counts = new Map(); tail = ""; chars = 0; pending = null; fired = false; },
		// Feed the next thinking delta; returns the repeated sentence the first time the rule holds.
		push(delta: string): Hit | null {
			if (fired) return null;
			chars += delta.length;
			const parts = (tail + delta).split(/[.!?]+(?=\s)|\n+/);
			tail = parts.pop() ?? "";
			for (const p of parts) {
				const s = normalize(p);
				if (!s || s.split(" ").length < MIN_WORDS) continue;
				const n = (counts.get(s) ?? 0) + 1;
				counts.set(s, n);
				if (n >= REPEATS && (!pending || n > pending.count)) pending = { sentence: s, count: n };
			}
			if (!pending || chars < MIN_CHARS) return null;
			fired = true;
			return pending;
		},
	};
}

export const steer = (h: Hit) =>
	`Your reasoning is repeating itself ("${h.sentence}" x${h.count}). Stop deliberating: take the safest option now and act (re-read current state before any change), or ask the user one short question.`;

// Past reasoning is re-sent every turn and the model imitates it, so a looping block is cut where the detector
// fires (fixed 20-char chunks: same input, same bytes, stable prompt prefix). null = healthy, keep as is.
export function trimLoop(text: string): string | null {
	const d = createDetector();
	for (let i = 0; i < text.length; i += 20) {
		const h = d.push(text.slice(i, i + 20));
		if (h) return `${text.slice(0, i + 20)}\n[reasoning trimmed: it repeated "${h.sentence}" — loop]`;
	}
	return null;
}
