#!/usr/bin/env bash
# ==========================================================================
#  seren-observatory-setup.sh  -  one-shot SerenObservatory installer (Linux + macOS)
#
#  The per-node management plane - was seren-agent, now seren-observatory on PyPI.
#  Follows the Memory/Loci pattern (template leaders).
#
#  USAGE
#    bash seren-observatory-setup.sh                # PyPI, local-only
#    bash seren-observatory-setup.sh --service      # + autostart (sudo on linux)
#    bash seren-observatory-setup.sh --wheel ./seren_observatory-0.1.0-py3-none-any.whl
#    bash seren-observatory-setup.sh --ref v0.1.0   # pin to a GitHub release tag
#
#  FLAGS
#    --port N         Port to listen on            (default 7777)
#    --host HOST      Bind address                 (default 0.0.0.0)
#    --token TOKEN    Set a bearer token
#    --gen-token      Generate a random bearer token
#    --wheel PATH     Install from a local .whl
#    --local DIR|URL  Install from a dev wheelhouse (seren-dev-publish.sh)
#    --ref TAG        Pin to a GitHub release tag
#    --repo SLUG      GitHub release repo
#    --service        Autostart via setup-observatory-service.sh
#    --instance NAME  Instance name
#    --root DIR  Install root: venvs, apps, stores, logs in one folder
#    --venv PATH      Override venv location
#    --just-this-box  One box and no cluster: binds 127.0.0.1 whatever --host
#                     says, and makes a token when there is none. For keeping
#                     this box's own services up to date (the Updates tab)
#    --corp           Behind an intercepting proxy: the OS trust store
#    --no-updates     Turn update checking OFF in the generated config
#    --ripple         Receive ripples: a hippocampus on another node wakes the
#                     model on THIS box (POST /api/v1/system/ripple)
#    --ripple-command CMD  What a ripple runs (default: claude -p "{message}")
#    --ripple-run-as USER  Whose account it runs as (default: you, the person
#                     running this - a root service drops to you)
#    --ripple-claude DIR  The model is Claude Code: `claude -p` run in DIR (the
#                     project its memory MCP servers are registered for) with
#                     those servers' tools pre-approved - read from the ripple
#                     user's ~/.claude.json. Implies --ripple
#                     (it is ON by default; this never blocks install)
#    -h, --help       This help
# ==========================================================================
set -euo pipefail

OS="$(uname -s)"
IS_MAC=false
[[ "$OS" == "Darwin" ]] && IS_MAC=true

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; B='\033[0;34m'; NC='\033[0m'
step() { echo -e "\n${B}==>${NC} $1"; }
ok()   { echo -e "${G}  ✓${NC} $1"; }
warn() { echo -e "${Y}  !${NC} $1"; }
die()  { echo -e "${R}ERROR:${NC} $1" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# -- bootstrap find_upward (needed before sourcing the lib) --------------------
find_upward() {
  local rel="$1" dir="${2:-$SCRIPT_DIR}"
  while [[ "$dir" != "/" && -n "$dir" ]]; do
    [[ -e "$dir/$rel" ]] && { echo "$dir/$rel"; return 0; }
    dir="$(dirname "$dir")"
  done
  return 1
}

# -- source the shared installer library ---------------------------------------
lib="$(find_upward "services/lib/seren-install-lib.sh" || true)"
[[ -z "$lib" ]] && die "seren-install-lib.sh not found. Keep the services/lib/ folder with the shared scripts."
source "$lib"

# -- defaults ------------------------------------------------------------------
PORT=7777
HOST="0.0.0.0"
TOKEN=""
GEN_TOKEN=false
KEPT_TOKEN=false
WHEEL=""
LOCAL=""
REF=""
REPO=""
INSTALL_SERVICE=false
# Empty = the unit runs as whoever installs it. Only meaningful with --service.
SERVICE_USER=""
UPDATES_OFF=false
JUST_THIS_BOX=false
CORP=false
RIPPLE=false
RIPPLE_COMMAND=""
RIPPLE_RUN_AS=""
RIPPLE_CLAUDE=""
INSTANCE=""
# Starwright's install root (~/seren/<install>): venvs, apps, stores and
# logs under one folder, absolute paths. Empty = the old layout.
ROOT=""
VENV_DIR="$HOME/seren-venvs/observatory"
APP_DIR="$HOME/seren-observatory"

# -- Starwright contract: identity + machine-readable metadata ----------------
# Consumed by `--describe`. flags/extras are DERIVED from the case branches
# below at runtime (see seren_flags_from_self), so adding a flag needs no edit
# here and this block can't drift from what the parser actually accepts.
SVC_NAME="seren-observatory"
SVC_DISPLAY="Seren Observatory"
SVC_DESC="The insight into the node"
SVC_GROUP="core"
SVC_PACKAGE="seren-observatory"
# Card colour in Seren Starwright - matches seren_observatory/app.py viewer accent
SVC_ACCENT="#f59056"

# --describe must answer with ZERO side effects: no venv, no network, no python.
# Scanned ahead of the parse loop so no other flag can have run anything first.
SEREN_INSTALL_ARGV="$(printf '%s
' "$@")"     # recorded on the install record, minus secrets
for _a in "$@"; do
  [[ "$_a" == "--describe" ]] && { seren_describe; exit 0; }
done

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port)      PORT="$2"; shift 2 ;;
    --host)      HOST="$2"; shift 2 ;;
    --token)     TOKEN="$2"; shift 2 ;;
    --gen-token) GEN_TOKEN=true; shift ;;
    --wheel)     WHEEL="$2"; shift 2 ;;
    --local)     LOCAL="$2"; shift 2 ;;
    --ref)       REF="$2"; shift 2 ;;
    --repo)      REPO="$2"; shift 2 ;;
    --service)   INSTALL_SERVICE=true; shift ;;
    --no-updates) UPDATES_OFF=true; shift ;;
    --just-this-box) JUST_THIS_BOX=true; shift ;;
    --corp)      CORP=true; shift ;;
    --ripple)    RIPPLE=true; shift ;;
    --ripple-command) RIPPLE_COMMAND="$2"; shift 2 ;;
    --ripple-run-as)  RIPPLE_RUN_AS="$2"; shift 2 ;;
    --ripple-claude)  RIPPLE_CLAUDE="$2"; RIPPLE=true; shift 2 ;;
    --service-user) SERVICE_USER="$2"; shift 2 ;;
    --instance)  INSTANCE="$2"; shift 2 ;;
    --root)     ROOT="$2"; shift 2 ;;
    --venv)      VENV_DIR="$2"; shift 2 ;;
    --json)     seren_json_on; shift ;;
    --describe) seren_describe; exit 0 ;;
    -h|--help)   awk 'NR>1{ if (/^#/) { sub(/^# ?/,""); print } else exit }' "$0"; exit 0 ;;
    *)           die "unknown flag: $1  (try --help)" ;;
  esac
done

# Refused here, before anything is installed.
RIPPLE_CLAUDE_LINES=""
if [[ -n "$RIPPLE_CLAUDE" ]]; then
  [[ -z "$RIPPLE_COMMAND" ]] || die "--ripple-claude writes the command itself; drop --ripple-command"
  RIPPLE_CLAUDE_LINES="$(seren_claude_ripple_lines "$RIPPLE_CLAUDE" 2 "${RIPPLE_RUN_AS:-${SUDO_USER:-$(id -un)}}")" || exit 1
fi

seren_layout "observatory"
CFG_PATH="$APP_DIR/seren-observatory.yaml"
if $JUST_THIS_BOX; then
  case "$HOST" in
    0.0.0.0|127.0.0.1|localhost|::1) ;;
    *) warn "--just-this-box binds 127.0.0.1, so --host $HOST is not used." ;;
  esac
  HOST="127.0.0.1"
fi
CONNECT_HOST="$HOST"; [[ "$HOST" == "0.0.0.0" ]] && CONNECT_HOST="127.0.0.1"
[[ -n "$INSTANCE" && "$PORT" == "7777" ]] && warn "Instance '$INSTANCE' using default port 7777 - may collide."

echo -e "${G}==========================================${NC}"
$IS_MAC && echo -e "${G}  SerenObservatory setup (macOS)${NC}" || echo -e "${G}  SerenObservatory setup (Linux)${NC}"
echo -e "${G}==========================================${NC}"

# -- 1. find Python ------------------------------------------------------------
PYBIN="$(find_python)"
[[ -n "$REF" && -z "$REPO" ]] && REPO="ChadRoesler/SerenObservatory"
PACKAGE="seren-observatory"

# -- 2. resolve wheel ----------------------------------------------------------
resolve_wheel

# -- 3. venv + install ----------------------------------------------------------
create_venv "$VENV_DIR"
VPY="$VENV_DIR/bin/python"
MCP=false; VECTOR=false
CORP_ARGS="$(pip_corp_args)"
# Build extras
EXTRAS_LIST=()
$CORP && EXTRAS_LIST+=("corp")
EXTRAS=""; [[ ${#EXTRAS_LIST[@]} -gt 0 ]] && EXTRAS="[$(IFS=,; echo "${EXTRAS_LIST[*]}")]"
pip_install "$VPY" "$WHEEL_SRC" "$EXTRAS" "$CORP_ARGS" ""

# -- 4. sanity check -----------------------------------------------------------
sanity_check "$VPY" "seren_observatory" ""

# -- 5. config ------------------------------------------------------------------
step "Writing config at $CFG_PATH"
mkdir -p "$APP_DIR"
if $JUST_THIS_BOX && [[ -z "$TOKEN" ]] && ! $GEN_TOKEN; then
  # Without a token the Updates tab can look and not touch. One already there is kept.
  if grep -qE '"observatory_token"[[:space:]]*:[[:space:]]*"[^"]' "${DATA_DIR:-$HOME/.seren}/secrets.json" 2>/dev/null; then
    ok "Keeping the token already in ${DATA_DIR:-$HOME/.seren}/secrets.json"
    KEPT_TOKEN=true
  else
    GEN_TOKEN=true
  fi
fi
$GEN_TOKEN && TOKEN="$("$VPY" -c 'import secrets; print(secrets.token_urlsafe(32))')"
if [[ -f "$CFG_PATH" ]]; then
  bak="$CFG_PATH.bak.$(date +%s)"; cp "$CFG_PATH" "$bak"; warn "Existing config backed up"
fi
# Under a root the config also names the roster, <root>/manifests - where
# setup-seren-service.sh writes this install's service manifests. Without it a
# second install's Observatory on this host lists (and restarts) this one's
# services out of the shared ~/.seren/services. No root: neither key, so the
# Observatory's defaults stand. installed_dir always: the install ledger is in
# the home of whoever runs this, and a unit running as anyone else has another.
cat > "$CFG_PATH" <<YAML
# SerenObservatory config - generated by seren-observatory-setup.sh
# The bearer TOKEN is NOT here - it's a safety interlock in
# ~/.seren/secrets.json ({"observatory_token": "..."}, chmod 600), written by
# this installer when --token / --gen-token is given.
server:
  host: ${HOST}
  port: ${PORT}
$([[ -n "$DATA_DIR" ]] && printf "  secrets_path: '%s'" "$DATA_DIR/secrets.json")
$([[ -n "$ROOT" ]] && printf "  manifests_dir: '%s'" "$ROOT/manifests")
  installed_dir: '${SEREN_INSTALLED_DIR:-$HOME/.seren/installed}'
$( $CORP && printf '\ntls:\n  trust_system_store: true\n' )
YAML

# THE TOKEN GOES WHERE THE OBSERVATORY READS IT. --gen-token used to mint one
# and hand it only to the launcher's env file - which the observatory never
# reads (auth.load_token opens ~/.seren/secrets.json and nothing else) - and
# then tell you to run a seren-secrets.sh that does not exist in this tree.
# So every install fell closed on its management endpoints, forever, while
# printing a token. Written here, merged into the file if one exists.
if [[ -n "$TOKEN" ]]; then
  SECRETS_HOME="$HOME"
  if [[ -n "$SERVICE_USER" && "$SERVICE_USER" != "$(id -un)" ]]; then
    SECRETS_HOME="$(getent passwd "$SERVICE_USER" 2>/dev/null | cut -d: -f6)"
    [[ -n "$SECRETS_HOME" ]] || SECRETS_HOME="/home/$SERVICE_USER"
    warn "The unit runs as $SERVICE_USER: writing the token to $SECRETS_HOME/.seren/secrets.json (needs sudo)"
  fi
  SECRETS_FILE="$SECRETS_HOME/.seren/secrets.json"
  # Under an install root the token lives in the root's store and the config
  # names it (server.secrets_path): a second cluster's observatory on this
  # host has its own, and nothing depends on whose ~ the unit runs in.
  [[ -n "$DATA_DIR" ]] && SECRETS_FILE="$DATA_DIR/secrets.json"
  _write_secret() {
    "$VPY" - "$1" "$2" <<'PY'
import json, os, sys
path, token = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
data = {}
if os.path.isfile(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f) or {}
    except Exception:
        data = {}
data["observatory_token"] = token
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
os.chmod(path, 0o600)
PY
  }
  if [[ "$SECRETS_HOME" == "$HOME" ]]; then
    _write_secret "$SECRETS_FILE" "$TOKEN"
  else
    sudo -u "$SERVICE_USER" env VPY="$VPY" bash -c "$(declare -f _write_secret); _write_secret '$SECRETS_FILE' '$TOKEN'"       || warn "could not write $SECRETS_FILE as $SERVICE_USER - write it by hand: {\"observatory_token\": \"...\"}"
  fi
  ok "Token written to $SECRETS_FILE (0600) - the management endpoints are armed"
fi

$UPDATES_OFF && cat >> "$CFG_PATH" <<'YAML'

# ── Update checking ───────────────────────────────────────────────────
# Turned OFF at install time by --no-updates. Update checking is on by
# default across the Seren family: it asks the package index whether a newer
# release exists and reports it on the service's info route. It NEVER
# upgrades anything. Flip this to true to turn it back on, or set
# SEREN_<SERVICE>_UPDATES_ENABLED=true in the unit file.
updates:
  enabled: false
YAML
if $RIPPLE; then
  # yaml single-quoted: backslashes stay literal, a ' is written ''
  _yq() { local v=${1//\'/\'\'}; printf "'%s'" "$v"; }
  # A variable, not inline: the } of {message} would close ${...:-...} early.
  RIPPLE_DEFAULT_COMMAND='claude -p "{message}"'
  # Inferred at setup: the person running the install is
  # whose login the command needs; a root service drops to them (runuser).
  cat >> "$CFG_PATH" <<YAML

# -- Ripple ---------------------------------------------------------------
# A hippocampus on another node wakes the model that lives on this box: at
# bedtime for a brief, and when drafts wait for review. It sends only the
# message; the command is this config's. Needs the Observatory's bearer.
ripple:
  enabled: true
$(if [[ -n "$RIPPLE_CLAUDE_LINES" ]]; then printf '%s' "$RIPPLE_CLAUDE_LINES"; else printf '  command: %s' "$(_yq "${RIPPLE_COMMAND:-$RIPPLE_DEFAULT_COMMAND}")"; fi)
  run_as: $(_yq "${RIPPLE_RUN_AS:-${SUDO_USER:-$(id -un)}}")
YAML
fi
[[ -n "$TOKEN" ]] && chmod 600 "$CFG_PATH"
ok "Config written"

# -- 5b. launcher ---------------------------------------------------------------
write_launcher "$APP_DIR" "seren-observatory" "$VPY" "seren_observatory" "$CFG_PATH"

# -- 6. optional autostart ------------------------------------------------------
if $INSTALL_SERVICE; then
  setup_autostart "$SCRIPT_DIR" "seren-observatory" "$APP_DIR" "$TOKEN" "$SVC_SUFFIX" "$VENV_DIR" "$SERVICE_USER"
fi

# -- done -----------------------------------------------------------------------
echo -e "${G}==========================================${NC}"
echo -e "${G}  SerenObservatory is set up ✓${NC}"
echo -e "${G}==========================================${NC}"
if ! $INSTALL_SERVICE; then
  echo -e "  Start it:        ${B}$APP_DIR/run-seren-observatory.sh${NC}"
fi
echo -e "  Ping:            ${B}http://${CONNECT_HOST}:${PORT}/api/v1/system/ping${NC}"
$JUST_THIS_BOX && echo -e "  Updates:         ${B}http://${CONNECT_HOST}:${PORT}/viewer${NC}   (the Updates tab; this box only)"
if [[ -n "$TOKEN" ]]; then
  echo -e "  Bearer token:    ${Y}${TOKEN}${NC}   (in ${SECRETS_FILE:-~/.seren/secrets.json})"
elif $KEPT_TOKEN; then
  echo -e "  Bearer token:    the one already in ${DATA_DIR:-$HOME/.seren}/secrets.json"
else
  echo -e "  ${Y}No token: the observatory FAILS CLOSED on start/stop/reboot until one exists.${NC}"
  echo -e "  ${Y}Re-run with --gen-token, or write ~/.seren/secrets.json: {\"observatory_token\": \"...\"}${NC}"
fi
echo -e "${G}Rip it and win. 🌭🔧${NC}"

# -- Starwright contract: structured completion event -------------------------
# Human banner above, machine-readable twin here. No-op without --json.
seren_emit_done "$SVC_NAME" "$CONNECT_HOST" "$PORT" "$INSTALL_SERVICE" "${TOKEN:-}"
