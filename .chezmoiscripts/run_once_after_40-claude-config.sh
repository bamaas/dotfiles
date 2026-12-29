#!/bin/sh
# Configure Claude Code tooling (lean-ctx, claude-hud, caveman).
# Runs on BOTH macOS host and Linux dev containers.
# Container-only: pre-seed theme + onboarding so Claude doesn't prompt on first launch.
set -eu

# mise shims (node / lean-ctx / claude / yq) must be resolvable here. Script 10
# already ran `mise install`, so the shims exist by now.
# ~/.local/bin stays ahead of the shims: mise points every shim it writes at
# whatever `mise` resolves to on PATH, so a shims-first PATH makes a reshim
# aim them all at shims/mise — self-referential, ELOOP for every tool.
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

mkdir -p "$HOME/.claude"

# Undo an installer's edit to a file this repo owns. Only safe for plain sources:
# a .tmpl source would be copied as unrendered template text.
restore_from_source() {
  [ -f "${CHEZMOI_SOURCE_DIR:-}/$1" ] && cp "$CHEZMOI_SOURCE_DIR/$1" "$2"
  return 0
}

# --- container-only: seed theme + onboarding --------------------------------
if [ -n "${DEVCONTAINER:-}" ] || [ -f /.dockerenv ]; then
  # theme (only if not already set)
  [ -f "$HOME/.claude/settings.json" ] || printf '{\n  "theme": "dark"\n}\n' > "$HOME/.claude/settings.json"
  # onboarding flag (only if missing / not already accepted)
  if ! grep -q hasCompletedOnboarding "$HOME/.claude.json" 2>/dev/null; then
    printf '{\n  "hasCompletedOnboarding": true\n}\n' > "$HOME/.claude.json"
  fi
fi

# --- lean-ctx MCP server (github:yvgude/lean-ctx, installed via mise) --------
# Registers the same stdio server the host uses. Local config only (no API/auth
# needed at build time). Absolute binary path via `mise which` so the MCP launch
# doesn't depend on PATH. `lean-ctx init` seeds the agent instructions + skill.
# The mise shim, not `mise which`: the resolved path carries the exact version and
# breaks on the next upgrade, while the shim keeps working.
LEANCTX_BIN="$HOME/.local/share/mise/shims/lean-ctx"
if [ -x "$LEANCTX_BIN" ] && command -v claude >/dev/null 2>&1; then
  # Remove first: `add` is a no-op on an existing entry, and lean-ctx rewrites
  # that entry to its versioned install path, which a reinstall deletes.
  # No LEAN_CTX_DATA_DIR: it pinned the server to the legacy ~/.lean-ctx while
  # the CLI and hooks read the XDG ~/.config/lean-ctx, so the two ran on
  # different configs.
  claude mcp remove lean-ctx -s user >/dev/null 2>&1 || true
  claude mcp add lean-ctx -s user -- "$LEANCTX_BIN" >/dev/null 2>&1 || true

  # `lean-ctx init` seeds ~/.claude/skills/lean-ctx, so its absence means first run.
  # It also rewrites its hook entries in settings.json to absolute versioned paths,
  # relocates the zshrc hook block, and appends its own instruction blocks to
  # CLAUDE.md — this repo owns all three, so restore them afterwards (a nested
  # `chezmoi apply` would deadlock). The CLAUDE.md here is a condensed rewrite:
  # the MCP server already states the ctx_* mapping at runtime, so re-adding the
  # upstream block would pay for it twice.
  # settings.json is restored from the applied target, not from the source dir:
  # the source is .chezmoitemplates/claude-settings.json (OS-conditional deny list),
  # so copying it raw would write template text instead of JSON. Files are applied
  # before run_once_after scripts, so the target is already the rendered copy.
  if [ ! -d "$HOME/.claude/skills/lean-ctx" ]; then
    settings_bak=""
    if [ -f "$HOME/.claude/settings.json" ]; then
      settings_bak="$(mktemp)"
      cp "$HOME/.claude/settings.json" "$settings_bak"
    fi
    "$LEANCTX_BIN" init --agent claude >/dev/null 2>&1 || true
    if [ -n "$settings_bak" ]; then
      cp "$settings_bak" "$HOME/.claude/settings.json"
      chmod 600 "$HOME/.claude/settings.json"
      rm -f "$settings_bak"
    fi
    restore_from_source dot_zshrc "$HOME/.zshrc"
    restore_from_source dot_claude/CLAUDE.md "$HOME/.claude/CLAUDE.md"
  fi
fi

# --- claude-hud statusline plugin (github.com/jarrodwatts/claude-hud) --------
# Two independent steps, two independent guards.
#
# 1. Install the plugin (git clone / file copy, no API auth). The guard tests the
#    plugin, not the setting: chezmoi has already written the tracked
#    settings.json, which ships both `statusLine` and `enabledPlugins`, so a
#    `"statusLine"` test is true on every fresh machine and used to skip the
#    install — leaving a statusLine that execs an empty plugin cache dir.
#    `claude plugin install` is a slow network round-trip, so only run it when the
#    plugin is not registered yet.
if command -v claude >/dev/null 2>&1 \
   && ! grep -q '"claude-hud@claude-hud"' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then
  claude plugin marketplace add jarrodwatts/claude-hud >/dev/null 2>&1 || true
  claude plugin install claude-hud@claude-hud -s user >/dev/null 2>&1 || true
fi

# 2. Wire the statusLine ourselves (`/claude-hud:setup` is interactive) — same
#    shape as the host, but resolving `node` off PATH (mise shim) and picking the
#    newest cached plugin build. Only when settings.json does not already carry a
#    statusLine: that file is chezmoi-managed, and `yq -i` rewrites it whole
#    (reordering every key), which would leave the target permanently dirty
#    against the source. Reached only where settings.json is minimal or absent.
if command -v yq >/dev/null 2>&1 \
   && ! grep -q '"statusLine"' "$HOME/.claude/settings.json" 2>/dev/null; then
  HUD_CMD="$(cat <<'EOF'
bash -c 'd=$(ls -dt "$HOME"/.claude/plugins/cache/claude-hud/claude-hud/*/ 2>/dev/null | head -1); exec node "${d}dist/index.js"'
EOF
)"
  export HUD_CMD
  yq -i -oj '
    .statusLine.type = "command" |
    .statusLine.command = strenv(HUD_CMD) |
    .enabledPlugins["claude-hud@claude-hud"] = true
  ' "$HOME/.claude/settings.json" 2>/dev/null || true
fi


# --- caveman prompt skill (github.com/juliusbrussee/caveman) -----------------
# Claude Code plugin — ultra-compressed communication mode.
# `claude plugin install` is a slow network round-trip, so only run it when the
# plugin is not registered yet — this script re-runs on every content change.
if command -v claude >/dev/null 2>&1 \
   && ! grep -q '"caveman@caveman"' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then
  claude plugin marketplace add JuliusBrussee/caveman >/dev/null 2>&1 || true
  claude plugin install caveman@caveman -s user >/dev/null 2>&1 || true
fi

# The plugin registers its own SessionStart/UserPromptSubmit hooks from
# .claude-plugin/plugin.json, so settings.json must NOT register them a second
# time: both copies fire and every prompt carries the caveman preamble twice.
# Nothing to copy out of the plugin cache either — the plugin runs its hooks
# from its own src/hooks/.
rm -f "$HOME/.claude/hooks/caveman-activate.js" \
      "$HOME/.claude/hooks/caveman-mode-tracker.js" \
      "$HOME/.claude/hooks/caveman-config.js"

# --- i-have-adhd output style (github.com/ayghri/i-have-adhd) ----------------
# The plugin stays silent until its SessionStart hook finds
# ~/.claude/.i-have-adhd-always, which this repo ships as
# dot_claude/empty_dot_i-have-adhd-always: that file is the always-on switch.
if command -v claude >/dev/null 2>&1 \
   && ! grep -q '"i-have-adhd@i-have-adhd"' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then
  claude plugin marketplace add ayghri/i-have-adhd >/dev/null 2>&1 || true
  claude plugin install i-have-adhd@i-have-adhd -s user >/dev/null 2>&1 || true
fi

# --- warp plugin: removed ----------------------------------------------------
# Idempotent removal so existing machines drop it on the next apply.
if command -v claude >/dev/null 2>&1 \
   && grep -q '"warp@claude-code-warp"' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null; then
  claude plugin uninstall warp@claude-code-warp >/dev/null 2>&1 || true
  claude plugin marketplace remove claude-code-warp >/dev/null 2>&1 || true
fi

# --- mem0 memory MCP (hosted: https://mcp.mem0.ai/mcp) ----------------------
# One memory backend on purpose. The `mem0@mem0-plugins` Claude Code plugin is
# deliberately NOT installed: two mem0 backends split writes across two stores.
# MEM0_API_KEY comes from ~/.config/mise/conf.d/secrets.local.toml (never committed).
# Remove first: `claude mcp add` is a no-op on an existing entry, so a rotated key
# would never reach it.
if command -v claude >/dev/null 2>&1 && [ -z "${MEM0_API_KEY:-}" ]; then
  echo "warning: MEM0_API_KEY not set, mem0-mcp not registered; add it to ~/.config/mise/conf.d/secrets.local.toml and re-run chezmoi apply" >&2
elif command -v claude >/dev/null 2>&1; then
  claude mcp remove -s user mem0-mcp >/dev/null 2>&1 || true
  # The remove above already ran, so a failed add leaves no entry at all: warn.
  # Its own output stays discarded because it can echo the header with the key.
  if ! claude mcp add -s user --transport http mem0-mcp https://mcp.mem0.ai/mcp \
    --header "Authorization: Bearer $MEM0_API_KEY" >/dev/null 2>&1; then
    echo "warning: claude mcp add failed, mem0-mcp is not registered; re-run chezmoi apply" >&2
  fi
fi

# --- tavily web search MCP (hosted: https://mcp.tavily.com/mcp/) -------------
# Key-in-URL rather than OAuth: Tavily's OAuth flow completes through a localhost
# callback listener, which a headless VM cannot serve.
# TAVILY_API_KEY comes from ~/.config/mise/conf.d/secrets.local.toml (never
# committed); skipped silently when the secret is not in the env.
if command -v claude >/dev/null 2>&1 && [ -n "${TAVILY_API_KEY:-}" ]; then
  claude mcp add -s user --transport http tavily \
    "https://mcp.tavily.com/mcp/?tavilyApiKey=$TAVILY_API_KEY" >/dev/null 2>&1 || true
fi

# --- jina MCP (hosted: https://mcp.jina.ai/v1) ------------------------------
# Keyless (no API key in the URL or a header), so no env-var guard needed —
# `include_tools=read_url` scopes the remote server to just read_url, the only
# tool the web-researcher subagent uses it for.
if command -v claude >/dev/null 2>&1; then
  claude mcp add -s user --transport http jina \
    "https://mcp.jina.ai/v1?include_tools=read_url" >/dev/null 2>&1 || true
fi

# --- lucidvault direct MCP: removed ------------------------------------------
# Port 8080 is now closed to the LAN; vault-agent (below) proxies the write
# tools through its own auth. Idempotent removal so existing machines drop
# the stale entry on the next apply.
if command -v claude >/dev/null 2>&1; then
  claude mcp remove -s user lucidvault >/dev/null 2>&1 || true
fi

# --- vault-agent MCP (LAN: 192.168.8.173:8765) ------------------------------
# One endpoint for `ask_vault` (vault + web research, run by the server's own
# restricted agent) plus LucidVault's 5 write tools (add_note / add_bookmark /
# edit_page / update_wiki / delete_page), proxied through unchanged. Search
# logic lives only on the server now; this laptop's CLAUDE.md just calls
# ask_vault. Auth now required: the server is no longer unauthenticated, so
# the bearer token travels in the Authorization header, same shape as mem0
# above. VAULT_AGENT_TOKEN comes from ~/.config/mise/conf.d/secrets.local.toml
# (never committed). A missing token warns instead of failing: dev containers
# have no token and must still apply. Before the warning, the skip was silent
# and left CLAUDE.md pointing at an ask_vault that was never registered.
# Remove first: unlike tavily above, this token is expected to rotate,
# and `claude mcp add` is a no-op on an existing entry (same lean-ctx gotcha
# higher up in this file) — without removing first, a rotated
# VAULT_AGENT_TOKEN would never reach an already-registered entry.
if command -v claude >/dev/null 2>&1 && [ -z "${VAULT_AGENT_TOKEN:-}" ]; then
  echo "warning: VAULT_AGENT_TOKEN not set, vault-agent MCP not registered; add it to ~/.config/mise/conf.d/secrets.local.toml and re-run chezmoi apply" >&2
elif command -v claude >/dev/null 2>&1; then
  claude mcp remove -s user vault-agent >/dev/null 2>&1 || true
  claude mcp add -s user --transport http vault-agent \
    http://192.168.8.173:8765/mcp \
    --header "Authorization: Bearer $VAULT_AGENT_TOKEN" >/dev/null 2>&1 || true
fi

# --- moraine session search (pipx:moraine-cli, installed by mise) ------------
# Local ingest + MCP backend on 127.0.0.1:8080, ClickHouse is remote (see
# dot_moraine/config.toml). `moraine setup integrations claude-code` is not
# used: its `claude plugin marketplace update` step hung on the git fetch
# (2026-12-10), so the three commands it wraps are run here instead. The plugin
# ships skills only, no hooks. The marketplace ref and the version guard follow
# the mise pin: bump all three together with dot_config/mise/config.toml.tmpl
# and .chezmoitemplates/claude-settings.json.
MORAINE_VERSION=0.7.8
if command -v claude >/dev/null 2>&1 && command -v moraine >/dev/null 2>&1; then
  if ! grep -A6 '"moraine@moraine"' "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null \
       | grep -q "\"version\": \"$MORAINE_VERSION\""; then
    claude plugin marketplace remove moraine >/dev/null 2>&1 || true
    claude plugin marketplace add "eric-tramel/moraine#v$MORAINE_VERSION" \
      --sparse .claude-plugin plugins >/dev/null 2>&1 || true
    claude plugin install moraine@moraine -s user >/dev/null 2>&1 \
      || echo "warning: moraine plugin install failed; re-run chezmoi apply" >&2
  fi
  if ! claude mcp get moraine >/dev/null 2>&1; then
    claude mcp add -s user --transport http moraine http://127.0.0.1:8080/mcp >/dev/null 2>&1 \
      || echo "warning: claude mcp add failed, moraine MCP is not registered; re-run chezmoi apply" >&2
  fi
  # Linux hosts with a user systemd: start moraine at boot (lingering) or login.
  if [ -f "$HOME/.config/systemd/user/moraine.service" ] \
     && systemctl --user show-environment >/dev/null 2>&1 \
     && ! systemctl --user is-enabled moraine.service >/dev/null 2>&1; then
    systemctl --user daemon-reload
    systemctl --user enable --now moraine.service >/dev/null 2>&1 \
      || echo "warning: could not enable moraine.service" >&2
  fi
fi

# --- graphify codebase knowledge graph (pipx:graphifyy, installed by mise) ---
# Registers the /graphify skill in ~/.claude/skills/graphify. The installer also
# appends a `## graphify` block to ~/.claude/CLAUDE.md restating the skill's own
# description — restore our copy, the skill listing already carries that.
if command -v graphify >/dev/null 2>&1 && [ ! -f "$HOME/.claude/skills/graphify/SKILL.md" ]; then
  graphify install --platform claude >/dev/null 2>&1 || true
  restore_from_source dot_claude/CLAUDE.md "$HOME/.claude/CLAUDE.md"
fi
