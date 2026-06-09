---
name: devcontainer-change
description: Install, update, or remove packages (apt/system, pip/Python, uv tools, npm globals) in this devcontainer the right way — live-patch the running container, then persist to .devcontainer for future builds. Use when asked to add/install/upgrade/remove a dnf/apt/pip/npm/uv package or tool, fix a "command not found", or change the devcontainer environment without a full rebuild. Knows when root is missing and emits the exact host command.
---

# devcontainer-change

Make environment changes to **this** devcontainer correctly. Every package
change is **two mandatory steps** (enforced by the
`.claude/agents/devcontainer-specialist.md` agent — delegate to it for
non-trivial changes):

1. **Live patch** the running container so work isn't blocked by a rebuild.
2. **Persist** the change to `.devcontainer/` (Dockerfile or canonical dep
   file) so future builds and teammates get it.

When step 1 needs root and the container can't provide it, you **cannot**
patch live from inside — you hand the user a host command instead, and still
do step 2.

Paths below are relative to the repo root (`/workspace`). The driver is
`.claude/skills/devcontainer-change/driver.sh`.

## This container's reality (verified, not assumed)

- Base image `node:20` → **Debian bookworm**, system pkg manager is
  **`apt-get`** (there is **no `dnf`** here, despite older docs).
- User is **`node`** (uid 1000) with **no passwordless sudo** — the firewall
  sudoers grant is commented out in the Dockerfile. So **any system/apt
  package needs a HOST command**; it cannot be installed in-container.
- These DO work in-container without root: **pip** (`--user
  --break-system-packages`), **uv tools**, **npm globals** (prefix
  `/usr/local/share/npm-global` is owned by `node`).
- Container id = the hostname (`cat /etc/hostname`). Runtime is `docker`
  (docker-outside-of-docker); the daemon socket is **not** reachable from
  inside, confirming host commands must run on the host.

## Run (agent path) — use the driver

First, see what the driver detects and confirm the boundary:

```bash
.claude/skills/devcontainer-change/driver.sh env
```

Self-test every path (run this once if you're unsure the skill still holds):

```bash
.claude/skills/devcontainer-change/driver.sh smoke
```

Then dispatch the actual change. The driver does the **live patch** and
prints the **persist reminder** (which file to edit for step 2):

```bash
# Python library (user site):
.claude/skills/devcontainer-change/driver.sh pip <pkg>

# CLI tool via uv:
.claude/skills/devcontainer-change/driver.sh uv <tool>

# Global npm CLI:
.claude/skills/devcontainer-change/driver.sh npm <pkg>

# System package — emits the HOST command (root needed, not available here):
.claude/skills/devcontainer-change/driver.sh apt <pkg>
```

`apt` exits non-zero (3) on the permission boundary by design — that's the
signal to stop and give the user the printed host command. Example output:

```text
docker exec -u root 492598d2b658 bash -lc 'apt-get update && apt-get install -y <pkg>'
```

Get that line for any arbitrary root command without running anything:

```bash
.claude/skills/devcontainer-change/driver.sh host-cmd "apt-get install -y tree"
```

## Step 2 — persist to .devcontainer (never skip)

The driver only live-patches. After it succeeds, edit the right file so the
change survives a rebuild:

| Change type | Where to persist |
| --- | --- |
| System / apt package | Add to the root `apt-get install -y ... \` block near the **top** of `.devcontainer/Dockerfile` (before `USER node`). |
| `uv` tool | Add a `RUN uv tool install <tool>` line **after** `USER node`. |
| npm global | Add a `RUN npm install -g <pkg>` line **after** `USER node`. |
| Python library (project dep) | `uv add <pkg>` (updates `pyproject.toml` + `uv.lock`); the devcontainer's `uv sync` then installs it. For a loose tool, add a `RUN pip install --user --break-system-packages <pkg>` line after `USER node`. |

Pin versions where stability matters (`pkg==1.2.3`). Provide the exact diff
so the user can commit it.

## Run (human path)

A human can run `docker exec -u root <id> ...` from their host terminal, or
rebuild the container via "Dev Containers: Rebuild Container" after step 2 is
committed. The live patch is the fast path; the rebuild is the durable one.

## Gotchas

- **`dnf` doesn't exist here.** The user's prompt and an older CLAUDE.md say
  "dnf"; the running container is Debian/apt. Use `apt-get`. `host-cmd` will
  happily template a `dnf` line, but it'll fail on this image — translate to
  the apt package name.
- **`sudo` is installed but unusable.** The `sudo` binary is present, so
  naive checks think root is reachable. It isn't — there's no NOPASSWD rule
  and `node` has no password. Always probe with `sudo -n true`, which the
  driver does (`have_root_now`).
- **pip needs `--break-system-packages`.** This is a PEP-668 externally-
  managed Debian Python. Plain `pip install --user <pkg>` errors; the flag is
  mandatory. The driver adds it.
- **npm globals don't need root** even though the prefix is under
  `/usr/local/share`. The Dockerfile chowns `npm-global` to `node`. Don't
  reach for sudo.
- **`docker` CLI works in-container but the daemon doesn't.** Don't try to
  `docker exec` into yourself from inside — the socket isn't mounted. The
  host command is for the user's host shell only.
- **Container id can change on rebuild.** `host-cmd` reads `/etc/hostname`
  live, so it's always current — don't hardcode the id from a past run.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `E: Could not open lock file ... are you root?` (apt) | Expected. Use `driver.sh apt <pkg>` and give the user the host command. |
| `error: externally-managed-environment` (pip) | Add `--break-system-packages` (driver does this). |
| `uv tool install` → `Executable already exists` | The tool's already installed; add `--force` to overwrite, or skip. |
| Installed but `command not found` | New `~/.local/bin` entry; `hash -r` or open a new shell. Confirm `~/.local/bin` is on PATH (it is in this image). |
| Change vanished after rebuild | Step 2 was skipped — the `.devcontainer` edit wasn't made/committed. |
