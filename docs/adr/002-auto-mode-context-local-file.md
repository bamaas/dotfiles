# ADR 002: Auto mode context stays in a local file

## Context

Claude Code's auto mode has a classifier that judges each action. It takes context
from an `autoMode` block (`environment`, `allow`, `soft_deny`, `hard_deny`): prose
that names the machines, deploy targets and projects the user trusts. Claude Code
reads that block from `~/.claude/settings.json`, from managed settings and from the
`--settings` flag, and never from a repository's `.claude/` folder
([Configure auto mode](https://code.claude.com/docs/en/auto-mode-config), read
2026-12-28).

`~/.claude/settings.json` is rendered from this repo, and this repo is public. Such
context names a private host, a user and a private project, and it says what an
agent may do there. On 2026-12-28 no tracked file here named a host or a user.

## Decisions

### D1. The `autoMode` block lives in `~/.claude/automode.local.json`

Status: Accepted (2026-12-28)

The file holds the whole block as one JSON object. It is untracked and listed in
`.chezmoiignore`. `dot_claude/modify_private_settings.json` merges it into the
rendered settings as the key `autoMode` when the file exists. A machine without the
file gets the settings as before.

To change the block: edit the local file, then `chezmoi apply ~/.claude/settings.json`.
`/auto-mode-setup` and `claude auto-mode reset` write to the live settings file
instead; the next apply puts the local file's block back.

Keep `"$defaults"` in every list of the block, or the built-in rules of that list
are replaced.

## Rejected

- **Entries in the tracked template.** That publishes them.
- **Placeholders in the template, values in chezmoi's local data.** Hides the
  names; still publishes which project deploys where and how.
- **Managed settings under `/etc`.** Outside this repo, needs root, lost on a
  rebuild.
- **`claude --settings <file>` through a shell alias.** A session started another
  way misses the block without any sign.
- **`~/.claude/settings.local.json`.** The docs do not list it as a place the
  classifier reads `autoMode` from.

## Verify with

```sh
git grep -n 'autoMode' -- .chezmoitemplates                   # no output: not in the tracked template
chezmoi cat ~/.claude/settings.json | jq 'has("autoMode")'    # true on a machine with the local file
claude auto-mode config | grep -c '<a phrase from the local file>'   # 1 or more: the classifier has it
```
