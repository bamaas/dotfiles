# ADR 001: Moraine session search

One file for every moraine decision. A decision that no longer holds is not
deleted: its status changes to `Superseded by D<n> (date)` and the new decision
is added below it. Volatile values (the version number) are not repeated here;
this file points at the place in the repo that holds them.

## Context

mem0 holds curated facts: preferences, gotchas, decisions. It does not hold what
was actually said and done in a session. [Moraine](https://moraine.sh) fills that
gap: it indexes agent session files (`~/.claude/projects/**/*.jsonl` and others)
into ClickHouse and serves keyword search over them through an MCP endpoint and
a monitor UI, both on `http://127.0.0.1:8080`.

Constraints found on 2026-12-10:

- Moraine has no upload API. Ingest reads session files from the local disk of
  the machine it runs on.
- `/mcp` is served on a loopback bind only, and neither `/mcp` nor the monitor
  has authentication.
- The only multi-host setup moraine documents is a local moraine stack with a
  remote ClickHouse ("one person running Moraine against an existing ClickHouse
  database").
- Moraine publishes no resource requirements. Measured here: about 325 MB on the
  devbox (ingest 311 MB, backend 13 MB) and about 1.3 GB for ClickHouse after a
  backfill of 787 MB of transcripts.

## Decisions

### D1. Moraine is the store for "what happened in an earlier session"

Status: Accepted (2026-12-10)

mem0 stays the only memory for curated facts. Moraine is added next to it for
raw session history. The routing row lives in `dot_claude/CLAUDE.md` and only
applies where the `mcp__moraine__*` tools are loaded.

### D2. Moraine runs on the devbox, ClickHouse runs remote in an LXC container

Status: Accepted (2026-12-10)

Ingest and the MCP backend run locally as the systemd user service
`moraine.service`. ClickHouse runs in unprivileged LXC 120 `clickhouse`
(`192.168.8.31`) on Proxmox host `192.168.8.8`. This is moraine's documented
remote-ClickHouse layout, it keeps the heavy part off the devbox, and a second
machine can join later without moving data.

### D3. Linux only: the Mac is not a moraine client

Status: Accepted (2026-12-10). Expected to be superseded when the Mac joins.

The mise entry, the plugin and marketplace entries in the Claude settings, the
moraine config and the systemd unit are all limited to `.chezmoi.os == "linux"`.
See "Adding the Mac" below for what joining takes.

### D4. Script 40 registers the plugin and MCP itself

Status: Accepted (2026-12-10)

`moraine setup integrations claude-code` is not used. Its
`claude plugin marketplace update` step hung on the git fetch, so
`.chezmoiscripts/run_once_after_40-claude-config.sh` runs the three commands it
wraps: marketplace add, plugin install, `claude mcp add`. The plugin ships
skills only, no hooks.

### D5. The moraine version is pinned

Status: Accepted (2026-12-10)

Every `moraine up` migrates the default database, so every machine that shares
the ClickHouse must run the same version. The pin lives in three places that
must change together:

- `dot_config/mise/config.toml.tmpl` (`pipx:moraine-cli`)
- `.chezmoitemplates/claude-settings.json` (marketplace `ref`)
- `.chezmoiscripts/run_once_after_40-claude-config.sh` (`MORAINE_VERSION`)

## Rejected

- **Everything on one VM, transcripts copied in with rsync.** Search lags behind
  by the sync interval, and how ingest handles rsynced files is undocumented.
- **Central MCP behind Nginx Proxy Manager with a bearer token.** `/mcp` is not
  served on a non-loopback bind. The proxy at `192.168.8.10` has no native
  bearer check, a 90 s read timeout and buffering on, so it would need raw nginx
  directives per host.
- **An own MCP wrapper.** It would repeat what a proxy does and break whenever
  moraine renames tools, which its docs say can happen in a minor release.
- **The Mac as a full client now.** Two ingest daemons writing to one database
  is not documented, and moraine has no machine identifier. Postponed, not
  ruled out.
- **A VM instead of a container.** `192.168.8.8` has 27.6 of 32 GB RAM allocated
  and no Debian cloud image; the Debian 13 container template was already there.
- **Other Proxmox hosts.** `192.168.8.5` runs Proxmox 6.2 with 2 GB RAM free.
  `192.168.8.4` was a fair alternative with less free disk.

## Verify-with

```sh
moraine status                                 # services, ingest health, coverage
moraine db doctor                              # ClickHouse reachable, no pending migrations
systemctl --user is-active moraine.service     # active
claude mcp list | grep moraine                 # ✔ Connected
curl -s http://192.168.8.31:8123/ping          # Ok.
chezmoi execute-template < .chezmoitemplates/claude-settings.json | jq empty
```

## Operations

### The ClickHouse container

This repo does not manage the container. Nothing here can rebuild it; the facts
below are what a rebuild by hand needs.

- LXC 120 `clickhouse` on `192.168.8.8`: unprivileged, 2 cores, 4096 MB RAM,
  512 MB swap, 20 GB on `local-lvm`, `192.168.8.31/24`, starts on boot. The
  devbox SSH key is root's key in the container.
- ClickHouse comes from the official apt repository, in the version moraine
  pins as `clickhouse_version` in its default config. The packages are on
  `apt-mark hold`.
- Drop-in files in `/etc/clickhouse-server`:
  - `config.d/10-moraine-network.xml`: listen on `0.0.0.0`.
  - `config.d/20-moraine-tuning.xml`: server memory ratio 0.75, mark and
    uncompressed cache 256 MiB each, 16 concurrent queries, noisy system logs
    removed, `query_log` kept for 30 days.
  - `users.d/10-default-local-only.xml`: user `default` reachable from
    localhost only.
- Database `moraine`. User `moraine`, allowed from `192.168.8.0/24`, with
  settings profile `moraine_profile` (1 GiB per query, 2 threads). Grants:
  `ALL ON moraine.*`, `SELECT ON system.*`, `KILL QUERY ON *.*`. Without
  `SELECT ON system.*` migration 035 fails on `system.parts`.
- The password is `CLICKHOUSE_PASSWORD` in
  `~/.config/mise/conf.d/secrets.local.toml`. The systemd unit gets it through
  the mise shim.

Open points: ClickHouse is reachable over plain HTTP on port 8123 from the LAN,
and its default ports 9000, 9004, 9005 and 9009 are open too. TLS through the
proxy at `192.168.8.10` and closing the unused ports have not been done.

### Bumping the version

1. Change the three places listed under D5.
2. `chezmoi apply`, then `systemctl --user restart moraine.service`.
3. `moraine db doctor` must report no pending migrations.

### Adding the Mac

1. Remove the three Linux conditions (mise template, Claude settings template,
   `.moraine` in `.chezmoiignore`).
2. Add a launchd agent that runs `moraine up`; the systemd unit is Linux only.
3. Put `CLICKHOUSE_PASSWORD` in the Mac's `secrets.local.toml`.
4. The Mac must reach `192.168.8.31` (home LAN or WireGuard).
5. Test with a few sessions before a full backfill: two ingest daemons on one
   database is the undocumented case. `moraine up --no-ingest` gives a
   read-only client without that risk.
6. Record the outcome here as a new decision and mark D3 as superseded.

### Monitor UI

From another machine: `ssh -L 8080:127.0.0.1:8080 <devbox>`, then open
`http://localhost:8080`.
