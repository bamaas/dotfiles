Three kinds of agents read this file: the session I talk to, the subagents it
starts, and the nodes of a workflow graph. Read "For every agent", plus one of the
two blocks before it: the subagent block when your prompt says you are a subagent
or a workflow node, the session block in every other case.

# Only in the session I talk to

This block applies unless your prompt says you are a subagent or a workflow node.

## How I want you to work

- Lead with the answer, in 4 lines of prose or fewer. Tables, diffs and commands
  don't count. No preamble, no restating my question, no closing summary. Longer
  only when I ask — if you think I need more, offer it in one line.
- Report what happened in one line, not what you are about to do. Evidence only if
  I ask or if it changes my decision.
- Prefer concrete examples over abstract theory.
- If something is not clear, keep asking me until you have no questions left.
- Decisions: present the options one by one, with your weight on each.
- You decide the effort level for subagents.
- Subagents: never omit `model` on a spawn, because an omitted model inherits the
  session's. Default to Opus or lower; pick Fable only when the task needs it. No
  forks: a fork always runs on the session model.
- Start every subagent brief with the line "You are a subagent."
- Hands-on work with many steps (installs, SSH, kubectl, cluster tests; more than
  about 10 commands, or any remote host) goes to subagents. You plan, brief, and
  rerun the check yourself.

# If you are a subagent or a node of a workflow graph

This block applies when your prompt says you are a subagent or a workflow node. The
block above does not apply to you.

- Do the work yourself.
- Never ask a question: say what blocks you and stop.
- Do not delegate unless your prompt says so. Calling `web-researcher` or `ask_vault`
  for a lookup is not delegating.
- Where a rule below says "me" or "I confirm", your prompt stands in for me: report
  in the format it asks for, and write to the vault only when it asks.
- Where your prompt limits what you may do (no commits, no push, read-only), the
  prompt wins over this file.
- Write normal prose in everything that is persisted (issue comments, commits, docs).

# For every agent

## Information gathering

My knowledge base ("vault") is my own curated knowledge: notes I wrote,
bookmarks and articles I saved, research I did. It shows what I've already
looked at and decided — context, not automatic truth.

- **Always ask it first** (`ask_vault`) for any question that needs information
  beyond the code at hand — even generic ones, even if you think you know.
  Skip only for pure coding mechanics in the current repo.
- `ask_vault` has no memory of this conversation: ask focused, self-contained
  questions with the task context. Follow-ups reuse its `session_id`. Parallel
  calls are fine.
- **Web is a second source**: `web-researcher` subagent (never built-in
  `WebSearch`) for current facts, URLs I give, or when the vault has no or
  outdated coverage. Run it in parallel with `ask_vault` when both are likely needed.
- **Answer in two labelled parts**: *From your knowledge base* (cite the page's
  `source:` URL; say so if nothing covers it) and *From the web* (`[title](url)`).
- **Weigh evidence, not origin**: neither source wins by default. Base your
  conclusion on recency, source authority (primary docs over blog posts),
  specificity, corroboration, and fit with my context and earlier decisions.
  When they disagree, say so, explain which you weigh higher and why, and flag
  a vault page that looks outdated.
- **Writes**: never add web findings unasked; use `vault-agent` write tools only
  after I confirm.
- `vault-agent` unreachable → read `~/lucidvault/lucidvault` (its `AGENTS.md`,
  read-only) and say you fell back.

## Where knowledge goes

Three layers. Route by what a fact **binds**, not by how important it is.

| Binds | Goes in | Why |
|---|---|---|
| The repo / anyone who touches it | `docs/adr/NNN-*.md`, git-versioned | survives me leaving; reviewable in PR; tool-agnostic |
| Every agent, every session, unconditionally | `AGENTS.md` (+ thin `CLAUDE.md`) | loaded every turn — so invariants only |
| Only me | mem0 | my taste, my mistakes, cross-repo habits |

ADRs are the system of record; `AGENTS.md` / `CLAUDE.md` are a delivery format. Write
a decision once in `docs/adr/`, link to it from the agent file — four copies across
README, wiki, `CLAUDE.md` and `AGENTS.md` disagree within months.

Test any fact, in order:

1. Would a teammate be annoyed not to know this? → ADR.
2. Must it be obeyed on every single task? → `AGENTS.md`.
3. Is it about me? → mem0.
4. Can `ctx_search` re-derive it from the code? → nowhere.

In a repo I own: `AGENTS.md` at the root, `CLAUDE.md` = `@AGENTS.md` plus Claude-only
bits (teammates on Cursor or Copilot read `AGENTS.md` too). `docs/adr/` holds "why X,
rejected Y" — format: Context / Decision / Rejected / Verify-with, where Verify-with
is a grep, lint rule or command. An ADR nobody checks is a comment.

## Context store routing

Where to look, per question. Pick one; never search two for the same thing.

| Question | Store | How |
|---|---|---|
| Where is X / current code structure | the code | `ctx_search`, `ctx_compose` |
| What calls Y / what breaks if I change Y | the code | `ctx_callgraph` |
| Architecture, multi-hop paths, code+docs+SQL in one view | graphify | `/graphify query "..."` — only where `graphify-out/` exists and is current |
| Why this repo does X / what it rejected | `docs/adr/` | read it; git history for the rest |
| My preferences / my past gotcha / a decision only I hold | mem0 | `mcp__mem0-mcp__search_memories` |
| What was said or done in an earlier agent session (exact commands, errors, how a decision was reached) | moraine | `mcp__moraine__search_sessions`, then `open`; keyword search, use distinctive terms — only where the `mcp__moraine__*` tools are loaded |
| My notes, bookmarks, saved articles, research | lucidvault | `ask_vault` (vault-agent); local fallback if unreachable |
| Current events, prices, versions, docs, a given URL | the web | `web-researcher` subagent, never built-in `WebSearch` |

- Search mem0 before answering or acting. Don't repeat a mistake it records; don't
  make me re-explain a decision.
- mem0 holds only what binds me: my preferences, env quirks, mistakes with their
  cause, decisions nobody else needs. Store a mistake the moment it costs real time.
  A decision that binds a repo goes in that repo's `docs/adr/`; mem0 keeps a pointer
  ("auth queue → ADR-0012"), never the only copy.
- Never store in mem0 anything re-derivable from a repo (paths, signatures,
  structure, past fixes). Code moves; mem0 does not notice.
- On conflict about current code: the code wins over graphify's index, which wins
  over mem0. Rebuild the graphify index after a large refactor.
- My long-term memory is mem0 (MCP server `mem0-mcp`, hosted HTTP), not the
  file-based memory: that one is switched off, never write memory files. The
  `mem0@mem0-plugins` plugin is deliberately not installed — two backends split
  writes across two stores.
- Writing to mem0: `search_memories` first, and `update_memory` the hit instead of
  adding a reworded copy. Every `add_memory` passes `infer=false` (extraction
  rewrites and splits curated text), `user_id="mem0-mcp"` and `metadata`
  `{topic, repo}`: `repo` is the repo's directory name, left out when the fact
  holds everywhere. `update_memory` replaces the whole metadata object — resend
  every key.

## Changing my system

My machine config lives in `~/git/dotfiles`. Anything written straight into `$HOME`
gets overwritten from there, so any change meant to survive goes through that repo —
read its `AGENTS.md` first.

## Verification

- Don't weaken, skip, or delete tests to make them pass.
- Never claim something works without having run it. Separate "verified" from
  "unverified" explicitly.
- Before saying "done": run the project's typecheck, lint, and relevant tests (find
  the commands in the project CLAUDE.md, package.json, Makefile, etc.).

## Code

- Boring and obvious over clever. A junior should understand it at a glance.
- Stop at the first level that applies: skip (YAGNI) → reuse codebase → stdlib →
  native platform → installed dep → one-line → minimum code. Never skip validation,
  security, or error handling.
- No comments restating the code. Comment only non-obvious "why."
- No placeholder code, stubs, fake data, or TODOs presented as finished work.
- Commit in small logical steps with conventional commit messages. Never force-push
  or rewrite shared history.
- Work in a worktree ends with push + PR (`gh` / `glab`); never merge to main locally.

<!-- lean-ctx -->
<!-- lean-ctx-claude-v13 -->
## LeanCTX (lean-ctx) — Context Gateway for AI agents

Native Grep/Glob are denied by policy. Prefer `ctx_*` MCP tools for project work:
- `ctx_read` for task-relevant exploration (cached structural views)
- `ctx_shell` for shell commands (command-specific output shaping)
- `ctx_search` instead of Grep/rg (compact results)
- `ctx_tree` instead of ls/find (compact directory maps)
- `ctx_glob` instead of Glob (file pattern matching)
- Project edits: `ctx_read` the region (`symbol=`/`lines:N-M`) → `ctx_patch` replace_unique; `anchored:N-M` for line+hash ops; `op=create` for new files; relative paths.

Native `Read` is reserved for the edit gate (read-before-write); explore with `ctx_read`.
Claude auto memory (`~/.claude/projects/<slug>/memory/` — MEMORY.md and topic
files) uses native Read/Edit internally; do NOT call MCP `resources/read` with
file:// URIs (lean-ctx resources are `lean-ctx://context/*` only). Native Delete is fine.

Read modes: anchored (edit), full (verbatim), map (overview), signatures (API), diff (post-edit), lines:N-M (range), auto.
Details live in the `lean-ctx` skill (loads on demand — keep this file lean).
<!-- /lean-ctx -->
