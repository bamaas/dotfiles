# ADR 004: CLAUDE.md is split by audience

## Context

`dot_claude/CLAUDE.md` becomes `~/.claude/CLAUDE.md`. Three kinds of agents read it:
the session the user talks to, the subagents that session starts, and the nodes of
a workflow graph that run as the same user.

The file used to mix rules for all of them. A rule written for the first kind
misleads the other two: "keep asking me until you have no questions left" makes a
subagent or a workflow node stall on a question nobody answers. The rule that long
hands-on work goes to subagents, added together with this split, would make a
subagent hand on the work it was started to do.

## Decisions

### D1. Three audience blocks under `#` headings

Status: Accepted (2026-12-29)

- `# Only in the session I talk to`: answer style, how to ask, when to delegate.
- `# If you are a subagent or a node of a workflow graph`: do the work, never ask,
  say what blocks you and stop.
- `# For every agent`: everything else.

The sections inside a block keep their `## ` headings and their text.

A new rule goes into the block of the audience it binds. A rule that binds all
three goes into "For every agent".

### D2. "For every agent" comes last

Status: Accepted (2026-12-29)

lean-ctx owns a block and rewrites it itself (see `AGENTS.md`); that block sits at
the end of the file. It holds rules for every agent, so the shared block is the
last one and the lean-ctx block lies inside it. Not tested: whether lean-ctx would
move its block back to the end if it stood elsewhere.

### D3. The prompt says which block applies

Status: Accepted (2026-12-29)

An agent cannot see who started it: the prompt of a headless run and the brief of a
subagent both arrive as an ordinary user message. So the subagent block applies
only when the prompt says "You are a subagent" or "You are a workflow node", and
the session block applies in every other case.

The session starts every subagent brief with "You are a subagent." (a rule in the
session block). A workflow puts "You are a workflow node." into each node prompt.
An agent definition with `omitClaudeMd: true` does not load the file and needs no
marker.

A prompt without the marker gets the session block, which is what every agent got
before the split.

### D4. For a subagent or node, the prompt stands in for the user

Status: Accepted (2026-12-29)

Some rules for every agent assume the user is present ("answer in two labelled
parts", "only after I confirm"), and some clash with a brief ("commit in small
steps" against "read-only"). The subagent block settles both in one place: where a
shared rule says "me" or "I confirm", the prompt stands in, and where the prompt
limits what the agent may do, the prompt wins. A lookup through `web-researcher` or
`ask_vault` does not count as delegating.

## Rejected

- **One file per audience.** All three load this one file; a second file would need
  something that picks it per audience, and this repo has nothing of the kind.
- **Sections as `###` under the audience headings.** Anything that finds a section
  by its `## ` heading text stops finding it.
- **The same rule repeated per audience.** Copies drift apart.
- **"If you cannot tell, use the subagent block."** The agent guesses, and the
  session the user talks to may stop where it should ask.
- **Rewording each shared rule that assumes the user is present.** The shared text
  changes, and the next such rule needs its own fix.
- **The subagent model rule in "For every agent".** A subagent spawns only when its
  prompt allows it, and that prompt can name the model; a spawning rule next to "do
  not delegate" reads like an invitation.

## Verify with

```sh
grep -n '^# ' dot_claude/CLAUDE.md                                # three audience headings, "For every agent" last
awk '/^# For every agent/{f=1} f&&/^## /' dot_claude/CLAUDE.md    # the six shared sections, then lean-ctx's own heading
tail -n 1 dot_claude/CLAUDE.md                                    # <!-- /lean-ctx -->
```
