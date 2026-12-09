import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const script = join(process.cwd(), ".agentic-workflows/scripts/session-gate.sh");
const markerDir = join(process.env.TMPDIR ?? tmpdir(), `agentic-gate-${process.getuid?.() ?? 0}`);

export default function (pi: ExtensionAPI) {
  if (!existsSync(script)) return;
  let pending: string | null = null;

  const run = (mode: "start" | "tool", ctx: any, extra: object = {}) =>
    spawnSync("bash", [script, mode], {
      input: JSON.stringify({ session_id: ctx.sessionManager.getSessionId(), cwd: ctx.cwd ?? process.cwd(), ...extra }),
      encoding: "utf8",
    });

  const arm = (_e: unknown, ctx: any) => {
    pending = run("start", ctx).stdout || null;
  };
  pi.on("session_start", arm);
  pi.on("session_compact", arm);

  pi.on("before_agent_start", async () => {
    if (!pending) return;
    const content = pending;
    pending = null;
    return { message: { customType: "frndos-session-gate", content, display: true } };
  });

  pi.on("tool_call", async (event: any, ctx: any) => {
    if (existsSync(join(markerDir, `${ctx.sessionManager.getSessionId()}.ack`))) return;
    const r = run("tool", ctx, { tool_name: event.toolName, tool_input: event.input });
    if (r.status === 2) return { block: true, reason: r.stderr.trim() };
  });
}
