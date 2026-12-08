---
name: connect-parabot
description: "Use when the parabot MCP (Doop at parabot.frndos.com) is missing or signed out in this agent: a Doop skill stopped because `get_profile` failed, parabot tools are absent, or someone asks \"sambungkan ke parabot\", \"pasang MCP parabot\", \"connect Doop to my agent\". Works for Claude Code and pi."
---

# Connect this agent to parabot

parabot is the team's Doop server: `https://parabot.frndos.com/mcp`, workspace frndOS. Every Doop skill in `web/.agents/skills/` (`doop-design-in-proposals`, `create-feature-canvas`, `doop-pr-link`) calls it. The connection is per person, per laptop: a browser sign-in with your own parabot account, stored by your agent outside every repository.

Fixed values, the same for everyone:
- Server name: **`parabot`**. The Doop skills and the tool names (`mcp__parabot__…`) depend on it.
- URL: **`https://parabot.frndos.com/mcp`**, HTTP transport.
- Sign-in: **browser OAuth**. The config holds only the name and the URL.

Agent keys (`dpk_…`) are for servers and CI. A laptop signs in through the browser, so a key never goes into an MCP config, a shell profile or a file in a repository. If someone offers one, decline and continue with the browser sign-in.

## Steps

1. **Check the connection.** Call parabot `get_profile` (in pi, `mcp({ tool: "parabot_get_profile" })`).
   - It returns the person's account: go to step 5.
   - The tool is missing, or the call fails with a sign-in or connection error: go on.

   Done when you know which of the two it is.

2. **Account.** Ask the person to open https://parabot.frndos.com and sign in with their work Lark account. They should see the workspace **frndOS** with canvases such as `Apps · Insights` and `frndUI v3 · Library`. No frndOS workspace: they ask a workspace owner (a designer or the team admin) for an invite. Stop here until they confirm they can see it.

   Done when the person has confirmed they see the frndOS workspace.

3. **Add the server** for the agent you are running in. Add it once, at user level, so it works in every workspace and nothing lands in a repository:

   | Agent | Add | Sign in |
   |---|---|---|
   | **Claude Code** | `claude mcp add --transport http --scope user parabot https://parabot.frndos.com/mcp` | The person types `/mcp` in Claude Code, picks `parabot` and approves in the browser |
   | **pi** with `pi-mcp-adapter` (`pi list` shows `npm:pi-mcp-adapter`) | Add `"parabot": { "url": "https://parabot.frndos.com/mcp" }` under `mcpServers` in `~/.pi/agent/mcp-adapter.json`; keep every other entry | `mcp({ action: "auth-start", server: "parabot" })`, then the person approves in the browser |
   | **pi** without the adapter | `pi mcp add parabot --url https://parabot.frndos.com/mcp` | `pi mcp login parabot` (or `/mcp login parabot` in a session), then the person approves in the browser |

   For another agent, use its HTTP MCP config with the same name and URL; the onboard skill's `references/mcp-configs.md` (section "parabot") has the formats.

   A `parabot` entry already there with this URL: keep it and go straight to its sign-in. An entry with another URL: replace only the URL.

   Done when the agent's MCP list shows `parabot` with the URL above (`claude mcp get parabot`; in pi, `mcp({})` or `pi mcp list`).

4. **Reload.** Claude Code: the server is live after `/mcp` sign-in; if its tools still do not show, the person restarts Claude Code. pi: `/reload` (adapter: `mcp({ connect: "parabot" })`).

   Done when the parabot tools are listed in this session.

5. **Verify.** Call `get_profile`, then `list_canvases`.

   Done when `get_profile` returns the person's own name and `list_canvases` includes `frndUI v3 · Library`. A different name means the browser signed in to someone else's account: sign out of parabot in that browser and repeat the sign-in in step 3.

6. **Hand back.** Tell the person, in their language, that parabot is connected (their name, and that the Library canvas is visible). If a Doop skill sent you here, go back to that skill's first step and continue the original task.

## When it still fails

| Symptom | Cause | Do |
|---|---|---|
| Sign-in page says no access, or `list_canvases` lacks the frndOS canvases | The account is not in the frndOS workspace | Step 2: ask a workspace owner for an invite |
| Browser opens no page | The agent runs on a machine without a browser (SSH, container) | Run the sign-in on the laptop; in pi the terminal also accepts the pasted redirect URL |
| Calls fail with 401 after working before | The sign-in expired or was revoked | Repeat only the sign-in of step 3 |
| `parabot.frndos.com` does not load at all | parabot is down | Tell the person and the team admin; nothing to fix in the agent |
| pi does not list this skill or the Doop skills | pi loads workspace `.agents/skills` only for a trusted folder | Restart pi in the workspace root and accept the trust prompt (or start once with `pi --approve`) |
