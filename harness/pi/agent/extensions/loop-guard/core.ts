// Pure core of the loop guard (no imports; node runs it with type stripping). OpenHands stuck-detector
// thresholds over the last 20 tool events since the last user message: the same call with the same
// result 4x, the same call ending in an error 3x, A-B-A-B ping-pong for 6 cycles.
export const WINDOW = 20, SAME = 4, ERRORS = 3, CYCLES = 6;

type Ev = { call: string; out: string; err: boolean };
export type Loop = { kind: "same" | "error" | "pingpong"; calls: string[]; text: string };

const norm = (v: unknown): unknown =>
	Array.isArray(v) ? v.map(norm)
	: v && typeof v === "object" ? Object.fromEntries(Object.keys(v).sort().map((k) => [k, norm((v as any)[k])]))
	: v;
export const callId = (name: string, args: unknown) => name + " " + JSON.stringify(norm(args ?? {}));

export function createGuard() {
	let events: Ev[] = [];
	let warned = new Set<string>();
	return {
		reset() { events = []; warned = new Set(); },
		// Before running a call: true when that call already drew a warning and is repeated again.
		shouldBlock: (name: string, args: unknown) => warned.has(callId(name, args)),
		// After a result: the loop found, with `escalate` set when it was already warned about.
		record(name: string, args: unknown, out: string, err: boolean): (Loop & { escalate: boolean }) | null {
			const call = callId(name, args);
			// A call outside the warned loop means the model changed approach: lift the block.
			if (!warned.has(call)) warned.clear();
			events.push({ call, out, err });
			if (events.length > WINDOW) events.shift();
			const last = (n: number) => events.slice(-n);
			const same = (xs: Ev[]) => xs.every((x) => x.call === xs[0].call);
			let loop: Loop | null = null;
			const s = last(SAME), e = last(ERRORS), p = last(CYCLES * 2);
			if (s.length === SAME && same(s) && s.every((x) => x.out === s[0].out))
				loop = { kind: "same", calls: [s[0].call], text: `${s[0].call} returned the same result ${SAME} times` };
			else if (e.length === ERRORS && same(e) && e.every((x) => x.err))
				loop = { kind: "error", calls: [e[0].call], text: `${e[0].call} failed ${ERRORS} times in a row` };
			else if (p.length === CYCLES * 2 && p[0].call !== p[1].call && p.every((x, i) => x.call === p[i % 2].call))
				loop = { kind: "pingpong", calls: [p[0].call, p[1].call], text: `alternating ${p[0].call} and ${p[1].call} for ${CYCLES} cycles` };
			if (!loop) return null;
			const escalate = loop.calls.some((c) => warned.has(c));
			loop.calls.forEach((c) => warned.add(c));
			return { ...loop, escalate };
		},
	};
}

export const steer = (l: Loop) =>
	`Loop guard: you are repeating yourself (${l.text}). Change approach or ask the user; repeating this call again will be blocked.`;
export const blockReason = (call: string) =>
	`Loop guard: ${call} was repeated after a warning. Try something different or ask the user.`;
