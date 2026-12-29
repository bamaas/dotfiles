# ADR 003: The live model choice survives an apply

## Context

`~/.claude/settings.json` is rendered from `.chezmoitemplates/claude-settings.json`.
Claude Code writes two keys of that file itself: `/model` saves the chosen model as
`model`, and every change of effort is saved per model under `modelSettings`
([Model configuration](https://code.claude.com/docs/en/model-config), read
2026-12-29).

So the live file drifted from the template without any hand edit. `chezmoi status`
reported it on every run, and an apply set the model back to the template's value.
On 2026-12-29 the live file had `model: fable` and three `modelSettings` entries,
the template `model: opus` and one entry.

## Decisions

### D1. `model` and `modelSettings` come from the live file

Status: Accepted (2026-12-29)

`dot_claude/modify_private_settings.json` copies both keys from the live file into
the rendered settings when the live file has them. The template's values are
defaults: they reach a machine without a settings file, or a live file without the
key. Every other key still comes from the template.

To change the model on a machine, run `/model` there. A new `model` value in the
template does not reach a machine that already has one.

Add a key to that list only when Claude Code writes the key itself.

## Rejected

- **Copy the live values into the template.** They are one machine's choice of the
  moment; the next `/model` drifts again.
- **`ANTHROPIC_MODEL` in `~/.zshrc.local`.** Covers `model` only, and Claude Code
  returns to that model at every launch, whatever `/model` saved.
- **`~/.claude/settings.local.json`.** The docs list `settings.local.json` for a
  project only, not for the user
  ([Settings](https://code.claude.com/docs/en/settings), read 2026-12-29).
- **Leave the drift.** `chezmoi status` stays dirty and every apply stops at an
  overwrite prompt.

## Verify with

```sh
chezmoi diff ~/.claude/settings.json               # no output after `/model` picked another model
chezmoi cat ~/.claude/settings.json | jq .model    # the live value
chezmoi execute-template --with-stdin "$(cat dot_claude/modify_private_settings.json)" </dev/null | jq .model   # the template's value: a machine without a settings file
```
