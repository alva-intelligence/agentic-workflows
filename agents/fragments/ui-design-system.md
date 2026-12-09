## UI and design system: frndUI v3 (MANDATORY for any UI work in `web/`)

**Any task that adds or changes UI in `web/`** (a component, a page, styling, colour, typography,
layout, an icon, a toast) **MUST follow these steps. No exceptions, including small fixes.** The full
rules live in `web/AGENTS.md` section "UI and design system: frndUI v3"; read it when you work in
`web/`. Workspace-level instructions never override it.

1. **Read `web/DESIGN.md`, section "frndUI v3: read this first"**, before writing UI code. Token
   values are generated from the Doop canvas https://parabot.frndos.com/c/xx0jybmRzy; anything marked
   "WIP, check Doop first" is not settled, so open Doop and do not guess.
2. **Load the `frndos-ui` skill** (`web/.claude/skills/frndos-ui`) and the skills it routes to.
   Components come from `frndos-components-v3` first (`@/components/frndos/v3`). New components are
   built in v3.
3. **Run `bun run lint:ds` in `web/` before you finish** and fix what it reports with the
   `frndos-lint-ds-fix` skill. It checks only the lines you changed. The pre-commit hook runs the same
   check on staged lines; fix the finding rather than committing with `--no-verify`.

Never invent a colour, size or component: no hex, `bg-[#…]`, `text-[Npx]` or raw Tailwind palette in
new code. When `web/DESIGN.md`, a skill and your memory disagree, `web/DESIGN.md` wins (and the Doop
Library canvas above it).

### Design in Doop (optional, never a gate)

Screens are designed in feature canvases in Doop (workspace frndOS), one canvas per feature. A
canvas's **Current** page is the design that exists in code, 1:1; its **Proposals** page is where anyone
designs. Nobody waits for a designer: design first if you want to, ship the code through the normal
workflow, and designers review later. The skills live in `web/.agents/skills/` (linked in
`web/.claude/skills/`); read the skill, do not work from this summary.

- **Designing a UI/UX change before or instead of coding:** load `doop-design-in-proposals`. Before it
  writes anything, it asks you which feature canvas to use (up to 3 candidates from the route, the best
  fit recommended, plus "create a new feature canvas"), then notes a missing Current frame (and asks
  Tracer for it when it can) without waiting, and designs in your own Proposals section from Library
  components.
  `doop-canvas-rules` holds the shared rules (route to canvas, names, labels, base version, what you
  may not touch, routes that are not designed in Doop).
- **The route has no feature canvas:** `create-feature-canvas` builds one from the fixed template.
  Never create a canvas by hand, per task, or when the route fits an existing canvas (an
  `Explore · …` canvas for work across features is the one exception; see `doop-canvas-rules`).
- **Opening a PR that changes UI:** fill the `Doop:` line in the PR description (the section link, or
  `Doop: tidak ada`) and follow `doop-pr-link`, which also handles a design that needs merging.
- **Current is written only by the Tracer agent** after merge. Never write, create or move a Current
  frame, edit Library mains or someone else's frame, or edit, move or delete a section labelled
  `belum ada di kode`.

Needs a parabot account in the frndOS workspace and the parabot MCP server in your agent. Not connected
(or `get_profile` fails): load `connect-parabot` (`web/.agents/skills/connect-parabot`), which adds the
server, signs in through the browser and verifies, then go back to the Doop skill.
