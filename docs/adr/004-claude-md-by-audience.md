# ADR 004: CLAUDE.md is split by audience

## Context

`dot_claude/CLAUDE.md` becomes `~/.claude/CLAUDE.md`. Three kinds of agents read it:
the session the user talks to, the subagents that session starts, and the nodes of
a workflow graph that run as the same user.

The file used to mix rules for all of them. A rule written for the first kind
misleads the other two: "keep asking me until you have no questions left" makes a
subagent or a workflow node stall on a question nobody answers, and "you plan,
subagents execute" makes it delegate the work it was started to do.

## Decisions

### D1. Three audience blocks under `#` headings

Status: Accepted (2026-12-29)

- `# Only in the session I talk to`: answer style, how to ask, when to delegate.
- `# If you are a subagent or a node of a workflow graph`: do the work, never ask,
  say what blocks you and stop.
- `# For every agent`: everything else.

Each of the first two blocks opens with a sentence that says when it applies. The
sections inside a block keep their `## ` headings and their text.

A new rule goes into the block of the audience it binds. A rule that binds all
three goes into "For every agent".

### D2. "For every agent" comes last

Status: Accepted (2026-12-29)

lean-ctx owns a block at the end of the file and rewrites it itself (see
`AGENTS.md`). That block holds rules for every agent, so the shared block is the
last one and the lean-ctx block lies inside it.

## Rejected

- **One file per audience.** All three load this one file; a second file would need
  something that picks it per audience, and this repo has nothing of the kind.
- **Sections as `###` under the audience headings.** Anything that finds a section
  by its `## ` heading text stops finding it.
- **The same rule repeated per audience.** Copies drift apart.

## Verify with

```sh
grep -n '^# ' dot_claude/CLAUDE.md     # three audience headings, "For every agent" last
grep -c '^## ' dot_claude/CLAUDE.md    # 8: seven sections of this repo and lean-ctx's own
tail -n 1 dot_claude/CLAUDE.md         # <!-- /lean-ctx -->
```
