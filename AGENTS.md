# dotfiles

chezmoi source for this machine's config. Every file here is applied into `$HOME`,
so **nothing written straight into `$HOME` survives** — the next `chezmoi apply`
overwrites it.

## Layout

| Source | Target |
|---|---|
| `dot_claude/CLAUDE.md` | `~/.claude/CLAUDE.md` |
| `.chezmoitemplates/claude-settings.json` | `~/.claude/settings.json` (mode 600), via `dot_claude/modify_private_settings.json` |
| `dot_claude/hooks/executable_*` | `~/.claude/hooks/*` |
| `dot_config/...` | `~/.config/...` |
| `dot_config/mise/config.toml.tmpl` | `~/.config/mise/config.toml` (all tool installs) |
| `.chezmoiscripts/run_once_after_*` | not applied — run after files, in name order |
| `.chezmoiexternal.toml` | third-party skills/plugins cloned into `$HOME` |

A file at the source root (`README.md`, this file) maps to `$HOME/<name>`, so every
repo-meta file must be listed in `.chezmoiignore`.

## Workflow

1. Edit the source here, never the target in `$HOME`.
2. `chezmoi apply` — add `--force <target>` when the target drifted on purpose.
3. `chezmoi status` must come back empty (a `R` line just means a script will re-run).
4. Commit. Conventional commits, small steps.

Tools go in `dot_config/mise/config.toml.tmpl`. Claude Code wiring (MCP servers,
plugins, skills, hooks) goes in `.chezmoiscripts/run_once_after_40-claude-config.sh`.

## Secrets

Never commit one. Machine-local secrets live in
`~/.config/mise/conf.d/secrets.local.toml` (chezmoi- and git-ignored); scripts read
them from the env, e.g. `MEM0_API_KEY`.

Claude Code settings are split for this reason: portable keys in
`.chezmoitemplates/claude-settings.json`, machine-local ones (`mcpServers`, anything
with a key in it) in `~/.claude/settings.local.json`, which Claude Code merges on top
and chezmoi ignores. Never move an MCP server with a key in its URL into the tracked
half.

The `autoMode` block (context for the auto mode classifier) names machines and
projects. It lives in `~/.claude/automode.local.json` and is merged into the rendered
settings when that file exists (ADR 002). Never put it in the tracked template.

## Decisions

`docs/adr/` holds why this repo does something and what it rejected. One file per
topic; a decision that no longer holds is marked superseded, not deleted.

- [ADR 001: Moraine session search](docs/adr/001-moraine-session-search.md)
- [ADR 002: Auto mode context stays in a local file](docs/adr/002-auto-mode-context-local-file.md)
- [ADR 003: The live model choice survives an apply](docs/adr/003-live-model-choice.md)
- [ADR 004: CLAUDE.md is split by audience](docs/adr/004-claude-md-by-audience.md)

## Gotchas that have already bitten

- **The moraine version is pinned in three places** that must change together,
  because every `moraine up` migrates the shared ClickHouse. See ADR 001, D5.

- **Installers write into managed files.** `graphify install` appends to
  `~/.claude/CLAUDE.md`; `lean-ctx init` rewrites hooks in `~/.claude/settings.json`,
  relocates its block in `~/.zshrc`, and appends to `~/.claude/CLAUDE.md` too. Script
  40 undoes each one via `restore_from_source` — only ever pass it a plain source, a
  `.tmpl` would be copied as unrendered template text. Run an installer by hand and
  you must copy the change back yourself, or the next apply reverts it.
- **A plugin's own hooks are already registered.** `.claude-plugin/plugin.json` can
  declare `SessionStart`/`UserPromptSubmit`, and `settings.json` declaring the same
  hook again does not replace it — both fire. That is how the caveman preamble was
  injected twice per session and its reminder twice per prompt. Before adding a hook
  to `.chezmoitemplates/claude-settings.json`, check the plugin does not ship it.
- **`lean-ctx` rewrites its CLAUDE.md blocks whenever the server starts**, not only
  at `init` — same deal as its hook entries in `settings.json`. So
  `dot_claude/CLAUDE.md` must carry the `<!-- lean-ctx -->` block exactly as lean-ctx
  writes it; condensing it just makes the target drift back within one session.
  Since 3.12 lean-ctx removes its old `<!-- lean-ctx-solution -->` block and writes
  the file with mode 600 (chezmoi sets it back; an unchanged file is not rewritten).
  Re-check after a version bump.
- **lean-ctx config lives in `~/.config/lean-ctx/config.toml`** (XDG layout, pinned
  by lean-ctx in `layout.toml`), source `dot_config/private_lean-ctx/`. The legacy
  `~/.lean-ctx/config.toml` is ignored and gets removed by lean-ctx. Never pass
  `LEAN_CTX_DATA_DIR` to the MCP server: it made the server read the legacy file
  while the CLI and hooks read the XDG one, so `ctx_*` silently ran on defaults.
- **Scripts here re-run on every content change**, so each block guards on its own
  result (`statusLine` present, plugin already in `installed_plugins.json`, skill dir
  exists). Without the guards an apply took minutes and left the target dirty.
- **`claude mcp add` argument order:** `-e` is variadic, so the server name comes
  first and the command after `--`. Wrong order fails with
  `error: missing required argument 'name'`, which `|| true` then hides.
- **Plugin cache dirs are not versioned by mtime.** Read `installPath` from
  `~/.claude/plugins/installed_plugins.json`; the newest directory is often not the
  installed one.
- **lean-ctx rewrites its own hook entries** in `~/.claude/settings.json` to its
  resolved, versioned binary path whenever the server starts: since 3.12 that is ten
  `command` strings (six `hook observe`, plus `read-dedup`, `rewrite`, `redirect` and
  `write-guard`), and it also owns their matchers and `onFailure`. The tracked copy
  matches what it writes; after a lean-ctx version bump, change the version in every
  `github-yvgude-lean-ctx/<version>/lean-ctx` path in
  `.chezmoitemplates/claude-settings.json`, start the new server once and compare its
  hook entries with `chezmoi cat` (matchers and new entries change too).
  Do **not** `chezmoi add ~/.claude/settings.json` any more: the source is a
  template and `add` would
  overwrite it with the rendered target, silently flattening the OS conditionals
  (on Linux that also means permanently losing the 34 macOS-only deny rules).
- **Claude Code and lean-ctx re-serialize `~/.claude/settings.json`** in their own
  key order, which used to show up as drift and block `chezmoi apply` on a TTY
  prompt. `dot_claude/modify_private_settings.json` keeps the live file when it is
  equal as JSON and only writes the template on a real content change.
  `model` and `modelSettings` are the exception: Claude Code writes both itself,
  so the live value wins (ADR 003).
- **`~/.claude/settings.json` is OS-conditional.** Its deny list drops 34 local-only
  rules (`sudo`, `systemctl`, `brew`, `dd`, the `Read(**/.ssh/*)` family …) on Linux,
  because a deny always beats an allow so the entry has to be absent, not overridden.
  What survives everywhere reaches past the machine or is policy: `kubectl`/`helm`
  mutations, force-push, `Grep`/`Glob` (lean-ctx forces `ctx_*`), and
  `Edit(~/lucidvault/lucidvault/**)`. JSON has no trailing commas, so the invariant
  is: every deny entry ends with a comma except the final `"Glob"`, and that last
  one sits outside any conditional. Adding an entry at the end of a guarded block is
  fine; making a guarded block the *last* thing in the array is not. Verify both
  branches before committing — `chezmoi execute-template < .chezmoitemplates/claude-settings.json | jq empty`
  locally for macOS and `ssh devbox chezmoi execute-template < .chezmoitemplates/claude-settings.json | jq empty`
  for Linux (`.chezmoi.os` comes from the running machine, so one host cannot render
  both).
- **Hook commands** use `$HOME` and the mise shims
  (`~/.local/share/mise/shims/<tool>`), never a versioned install path. The one
  exception is lean-ctx's own entries, which lean-ctx rewrites to its versioned path
  (see above).
- **Never let the shims dir precede `~/.local/bin` on PATH**, and never install
  `mise` as a mise tool (`aqua:jdx/mise`). mise points every shim it writes at
  whatever `mise` resolves to on PATH. With a `mise` shim present and a
  shims-first PATH, one `mise reshim` aims all ~250 shims at `shims/mise`, which
  then points at itself — `too many levels of symbolic links` for every tool.
  Recover with `PATH=~/.local/bin:$PATH ~/.local/bin/mise reshim --force`.
  `disable_tools` in `dot_config/mise/config.toml.tmpl` blocks the same pin from
  any project config, so a repo cannot reintroduce it.
