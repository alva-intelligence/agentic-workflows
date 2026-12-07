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
new code. When `web/DESIGN.md`, a skill and your memory disagree, `web/DESIGN.md` wins (and Doop above
it).

### Design in Doop (optional, never a gate)

Every screen has a feature canvas in Doop (workspace frndOS). Its **Current** page is the design that
exists in code, 1:1; its **Proposals** page is where anyone designs. Nobody waits for a designer:
design first if you want to, merge the code, and designers review later. The skills live in
`web/.agents/skills/` (linked in `web/.claude/skills/`); read the skill, do not work from this summary.

- **Designing a UI/UX change before or instead of coding:** load `doop-design-in-proposals`. It picks
  the canvas from the route, asks for the Current frame when it is missing (without waiting), and
  designs in your own Proposals section from Library components. `doop-canvas-rules` holds the shared
  rules (route to canvas, names, labels, base version, what you may not touch).
- **The route has no feature canvas:** `create-feature-canvas` builds one from the fixed template.
  Never create a canvas by hand, per task, or when the route fits an existing canvas.
- **Opening a PR that changes UI:** fill the `Doop:` line in the PR description (the section link, or
  `Doop: tidak ada`) and follow `doop-pr-link`, which also handles a design that needs merging.
- **Current is written only by the Tracer agent** after merge. Never write or create a Current frame,
  edit Library mains, edit someone else's frame, or move a section labelled `belum ada di kode`.

Needs a parabot account in the frndOS workspace and the parabot MCP server in your agent; without it,
the skills stop and say how to set it up.

> `web/AGENTS.md` is maintained in the frnd-web repo, not generated. `update-check.sh` and
> `generate-agents.sh` write only the workspace root's `AGENTS.md`: run from inside `web/` (or any
> service repo) they skip the git checkout and use the installed workspace above it
> (`.agentic-workflows/`), and stop when there is none.
