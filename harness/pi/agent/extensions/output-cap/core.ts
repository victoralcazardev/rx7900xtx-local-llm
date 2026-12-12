// Pure core of the output cap (no imports; node runs it with type stripping). A result over the
// threshold keeps its head and tail, with a one-line notice between them; the caller spills the full text.
export const MAX_LINES = 250;
export const MAX_BYTES = 12_000;
export const HEAD_LINES = 100;
export const TAIL_LINES = 150;
export const HEAD_BYTES = 4_800;
export const TAIL_BYTES = 7_200;
export const MAX_LINE_CHARS = 1_000;

const bytes = (s: string) => new TextEncoder().encode(s).length;
const clip = (l: string) => (l.length > MAX_LINE_CHARS ? `${l.slice(0, MAX_LINE_CHARS)}…[+${l.length - MAX_LINE_CHARS} chars]` : l);

export function overThreshold(text: string): boolean {
	return bytes(text) > MAX_BYTES || text.split("\n").length > MAX_LINES;
}

/** Head + notice + tail, or null when the text is small enough. `fullPath` is where the full text lives. */
export function cap(text: string, fullPath: string, hint = ""): string | null {
	if (!overThreshold(text)) return null;
	const lines = text.split("\n");
	let h = 0, hb = 0;
	while (h < Math.min(HEAD_LINES, lines.length)) {
		const b = bytes(clip(lines[h])) + 1;
		if (hb + b > HEAD_BYTES && h > 0) break;
		hb += b; h++;
	}
	let t = 0, tb = 0;
	while (t < TAIL_LINES && h + t < lines.length) {
		const b = bytes(clip(lines[lines.length - 1 - t])) + 1;
		if (tb + b > TAIL_BYTES && t > 0) break;
		tb += b; t++;
	}
	const omitted = lines.slice(h, lines.length - t);
	const omittedBytes = bytes(omitted.join("\n"));
	const notice = `[output capped: ${omitted.length} lines (${omittedBytes} bytes) omitted of ${lines.length} lines (${bytes(text)} bytes); full output: ${fullPath}${hint ? ` — ${hint}` : ""}]`;
	return [...lines.slice(0, h).map(clip), notice, ...lines.slice(lines.length - t).map(clip)].join("\n");
}

/** cap + spill: `write(path, fullText)` runs only when the text is capped. */
export function capAndSpill(text: string, fullPath: string, write: (p: string, t: string) => void, hint = ""): string | null {
	if (!overThreshold(text)) return null;
	write(fullPath, text);
	return cap(text, fullPath, hint);
}
