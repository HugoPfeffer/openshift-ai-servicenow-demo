#!/usr/bin/env bash
# devcontainer-change driver
# ---------------------------------------------------------------------------
# Dispatches a package operation down the correct path for THIS devcontainer
# and tells you, deterministically, whether it can be done in-container or
# must be handed to the host. Every path was verified on this container
# (Debian bookworm / node:20, user `node` uid 1000, NO passwordless sudo).
#
# It does ONE of the two mandated steps: the live patch. You (or the
# devcontainer-specialist agent) must still patch .devcontainer for future
# builds. The script prints a reminder of exactly which file to edit.
#
# Usage:
#   driver.sh env                 # print detected facts (pkg mgr, sudo, id)
#   driver.sh smoke               # exercise every path, prove the skill works
#   driver.sh pip   <pkg...>      # live install Python pkg (user site)
#   driver.sh uv    <pkg...>      # live install a CLI tool via uv
#   driver.sh npm   <pkg...>      # live install a global npm CLI
#   driver.sh apt   <pkg...>      # try apt; on the (expected) perm failure,
#                                 #   print the exact HOST command to run
#   driver.sh host-cmd <cmd...>   # just print the host docker-exec line for
#                                 #   an arbitrary root command (no execution)
# ---------------------------------------------------------------------------
set -uo pipefail

CID="$(cat /etc/hostname)"                 # = short container id unless overridden
RUNTIME="docker"                           # devcontainer uses docker-outside-of-docker
command -v podman >/dev/null 2>&1 && [ ! -S /var/run/docker.sock ] && RUNTIME="podman"

c_red()  { printf '\033[31m%s\033[0m\n' "$*"; }
c_grn()  { printf '\033[32m%s\033[0m\n' "$*"; }
c_ylw()  { printf '\033[33m%s\033[0m\n' "$*"; }
hr()     { printf '%.0s-' {1..70}; echo; }

have_root_now() {
  [ "$(id -u)" -eq 0 ] && return 0
  sudo -n true 2>/dev/null && return 0
  return 1
}

host_cmd() {  # $* = command to run as root on the host
  echo "${RUNTIME} exec -u root ${CID} $*"
}

devcontainer_reminder() {  # $1 = which canonical file/section to also patch
  hr
  c_ylw "STEP 2 (do not skip) — persist for future builds:"
  echo "  $1"
  echo "  The live patch above is lost on the next rebuild until you do this."
  echo "  Tip: the .claude/agents/devcontainer-specialist.md agent enforces both steps."
}

cmd_env() {
  echo "container id (hostname) : ${CID}"
  echo "container runtime       : ${RUNTIME}"
  echo "user                    : $(id -un) (uid $(id -u))"
  if have_root_now; then
    c_grn "root available now      : yes (id 0 or passwordless sudo)"
  else
    c_red "root available now      : NO  -> apt/system pkgs need a HOST command"
  fi
  echo "os                      : $(. /etc/os-release; echo "$PRETTY_NAME")"
  echo "system pkg manager      : $(command -v apt-get >/dev/null && echo apt-get || (command -v dnf >/dev/null && echo dnf || echo none))"
  echo "python                  : $(python3 --version 2>&1)  (user site: $(python3 -m site --user-site))"
  echo "uv                      : $(uv --version 2>&1)"
  echo "npm global prefix       : $(npm config get prefix 2>/dev/null)"
}

cmd_pip() {
  [ $# -ge 1 ] || { c_red "usage: driver.sh pip <pkg...>"; return 2; }
  c_grn "Live patch: pip install --user --break-system-packages $*"
  pip install --user --break-system-packages "$@" || { c_red "pip install failed"; return 1; }
  devcontainer_reminder "Add '$*' to the canonical dep file (pyproject.toml / requirements.txt) so 'uv sync' / pip picks it up. uv project? -> run 'uv add $*' which also updates uv.lock."
}

cmd_uv() {
  [ $# -ge 1 ] || { c_red "usage: driver.sh uv <tool...>"; return 2; }
  c_grn "Live patch: uv tool install $*"
  uv tool install "$@" || { c_red "uv tool install failed"; return 1; }
  devcontainer_reminder "Add a 'RUN uv tool install $*' line to .devcontainer/Dockerfile (after 'USER node')."
}

cmd_npm() {
  [ $# -ge 1 ] || { c_red "usage: driver.sh npm <pkg...>"; return 2; }
  c_grn "Live patch: npm install -g $*"
  npm install -g "$@" || { c_red "npm install -g failed"; return 1; }
  devcontainer_reminder "Add a 'RUN npm install -g $*' line to .devcontainer/Dockerfile (after 'USER node')."
}

cmd_apt() {
  [ $# -ge 1 ] || { c_red "usage: driver.sh apt <pkg...>"; return 2; }
  if have_root_now; then
    c_grn "Live patch (root available): apt-get update && apt-get install -y $*"
    if [ "$(id -u)" -eq 0 ]; then apt-get update && apt-get install -y "$@"; else sudo apt-get update && sudo apt-get install -y "$@"; fi
    devcontainer_reminder "Add '$*' to the root 'apt-get install -y ... \\' block near the top of .devcontainer/Dockerfile (before 'USER node')."
    return $?
  fi
  hr
  c_red "PERMISSION BOUNDARY: installing system packages needs root, and this"
  c_red "container's 'node' user has no (passwordless) sudo. Cannot patch live"
  c_red "from inside the container. Hand the user this HOST command:"
  hr
  c_ylw "  $(host_cmd "bash -lc 'apt-get update && apt-get install -y $*'")"
  hr
  devcontainer_reminder "Add '$*' to the root 'apt-get install -y ... \\' block near the top of .devcontainer/Dockerfile (before 'USER node'). The host command is a one-off; the Dockerfile edit is what makes it survive a rebuild."
  return 3
}

cmd_host_cmd() {
  [ $# -ge 1 ] || { c_red "usage: driver.sh host-cmd <cmd...>"; return 2; }
  host_cmd "$*"
}

cmd_smoke() {
  echo "### devcontainer-change smoke — proving each path on this container"
  hr; cmd_env; hr
  local tmp; tmp="$(mktemp -d)"
  c_grn "[1/4] pip user install (expect: works in-container)"
  pip install --user --break-system-packages --quiet cowsay >/dev/null 2>&1 \
    && python3 -c 'import cowsay' 2>/dev/null && c_grn "    OK: cowsay importable" || c_red "    FAIL"
  c_grn "[2/4] uv tool install (expect: works in-container)"
  uv tool install --quiet rich-cli >/dev/null 2>&1 && c_grn "    OK: $(command -v rich || echo 'rich on PATH after rehash')" || c_red "    FAIL"
  c_grn "[3/4] npm global prefix writable (expect: yes)"
  [ -w "$(npm config get prefix)" ] && c_grn "    OK: $(npm config get prefix) writable by $(id -un)" || c_red "    FAIL"
  c_grn "[4/4] apt without root (expect: blocked -> host command emitted)"
  if have_root_now; then c_ylw "    root available; apt would run in-container here"; else
    c_grn "    OK: correctly blocked. Host command would be:"
    echo "      $(host_cmd "bash -lc 'apt-get install -y <pkg>'")"
  fi
  rm -rf "$tmp"; hr; c_grn "smoke complete"
}

main() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    env)       cmd_env "$@";;
    smoke)     cmd_smoke "$@";;
    pip)       cmd_pip "$@";;
    uv)        cmd_uv "$@";;
    npm)       cmd_npm "$@";;
    apt)       cmd_apt "$@";;
    host-cmd)  cmd_host_cmd "$@";;
    *) cat <<EOF
devcontainer-change driver — pick the right package path for THIS container.

  driver.sh env              show detected facts (pkg mgr, sudo, container id)
  driver.sh smoke            exercise every path (self-test)
  driver.sh pip  <pkg...>    Python pkg, user site (in-container)
  driver.sh uv   <tool...>   CLI tool via uv (in-container)
  driver.sh npm  <pkg...>    global npm CLI (in-container)
  driver.sh apt  <pkg...>    system pkg; emits HOST command if root is missing
  driver.sh host-cmd <cmd>   print the host '${RUNTIME} exec -u root' line

Every path does the LIVE patch only. Always also patch .devcontainer for
future builds (the script prints which file). See SKILL.md.
EOF
       [ -n "$sub" ] && return 2 || return 0;;
  esac
}
main "$@"
