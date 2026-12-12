// Caps tool output for small local models: a result over ~250 lines / 12 KB keeps its head and tail,
// and the full text goes to a 0600 file the model can read with the read tool. Pure logic in
// output-cap/core.ts. Remove this file and ./output-cap/ to drop the cap. No model calls, no timers.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { capAndSpill, cap, overThreshold } from "./output-cap/core.ts";

const SKIP = new Set(["todo"]);
const READ_HINT = "use the read tool with offset/limit to see a range";

export default function (pi: ExtensionAPI) {
	let n = 0;
	pi.on("tool_result", (event, ctx) => {
		if (SKIP.has(event.toolName)) return;
		const parts = event.content as { type: string; text?: string }[];
		const texts = parts.filter((p) => p.type === "text");
		if (!texts.length) return;
		const text = texts.map((p) => p.text ?? "").join("\n");
		if (!overThreshold(text)) return;
		const root = join(tmpdir(), "pi-local-output", ctx.sessionManager.getSessionId());
		const hint = event.toolName === "read" ? READ_HINT : "";
		const readPath = String((event.input as { path?: unknown })?.path ?? "");
		// Reading a spill file back: cap it again but do not spill a copy of a copy.
		const out = event.toolName === "read" && readPath.startsWith(root + "/")
			? cap(text, readPath, hint)
			: capAndSpill(text, join(root, `${++n}.log`), (p, t) => {
				mkdirSync(root, { recursive: true, mode: 0o700 });
				writeFileSync(p, t, { mode: 0o600 });
			}, hint);
		if (out === null) return;
		return { content: [{ type: "text", text: out }, ...parts.filter((p) => p.type !== "text")] };
	});
}
