#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════
#  The Observatory card for one box and no cluster (9 Dec 2026).
#
#  A work computer runs Memory, Loci, the Hippocampus and the Callosum, and
#  wants an Observatory for its Updates tab and nothing else. The REAL card,
#  its lib stubbed where it would reach the network. Proves:
#    - --describe offers --just-this-box and --corp as switches
#    - the default is still the LAN, with no token made
#    - --just-this-box binds loopback (over a --host too, and says so), makes a
#      token, and keeps the one it finds on a reinstall
#    - the install ledger is named in the config: an Observatory running as
#      another account has another ~, and found no records there
#    - --corp: the corp extra, tls.trust_system_store, and the record says so
#    - the PowerShell twin offers the same flags, and asks PyPI by default
#
#  Run:  bash services/tests/test-observatory-box.sh   (Git Bash is fine)
# ══════════════════════════════════════════════════════════════
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PASS=0; FAILS=0
ok_()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad()  { FAILS=$((FAILS+1)); echo "  FAIL $1"; }
has()  { if grep -qF -- "$2" <<<"$3"; then ok_ "$1"; else bad "$1: no [$2] in: $3"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$3"; then bad "$1: [$2] is there"; else ok_ "$1"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PY=""; for c in python3 python; do "$c" -c 'import json' >/dev/null 2>&1 && { PY="$(command -v $c)"; break; }; done
[[ -n "$PY" ]] || { echo "no python"; exit 1; }

# The card, beside a lib that is the real one with the installing taken out.
mkdir -p "$T/services/bash" "$T/services/lib" "$T/home"
cp "$HERE/services/bash/seren-observatory-setup.sh" "$T/services/bash/"
cp "$HERE/services/lib/"*.py "$T/services/lib/"
cat > "$T/services/lib/seren-install-lib.sh" <<SH
source "$HERE/services/lib/seren-install-lib.sh"
find_python()   { echo "$PY"; }
resolve_wheel() { WHEEL_SRC=stub; }
create_venv()   { mkdir -p "\$1/bin"; printf '#!/usr/bin/env bash\nexec "%s" "\$@"\n' "$PY" > "\$1/bin/python"; chmod +x "\$1/bin/python"; }
pip_install()   { echo "PIP [\$3] [\$4]" >&2; }
sanity_check()  { :; }
write_launcher() { :; }
SH
card() { HOME="$T/home" SEREN_INSTALLED_DIR="$T/ledger" bash "$T/services/bash/seren-observatory-setup.sh" --root "$T/root" "$@" 2>&1; }
CFG="$T/root/apps/observatory/seren-observatory.yaml"
SECRET="$T/root/stores/observatory/secrets.json"
REC="$T/ledger/seren-observatory.json"
fresh() { rm -rf "$T/root" "$T/ledger"; }

echo "== --describe"
D="$(bash "$HERE/services/bash/seren-observatory-setup.sh" --describe)"
for f in just-this-box corp; do
  grep -qE "\"switches\":\[[^]]*\"$f\"" <<<"$D" && ok_ "--$f is a switch (a check box)" || bad "--$f is not a switch: $D"
done
grep -qE '"extras":\[[^]]*"corp"' <<<"$D" && ok_ "corp is an extra" || bad "corp is not an extra"

echo "== a node, as before"
OUT="$(card)"; RC=$?
[[ $RC -eq 0 ]] && ok_ "it installs" || bad "rc=$RC: $OUT"
C="$(cat "$CFG")"
has "on the LAN" "host: 0.0.0.0" "$C"
hasnt "no tls block" "trust_system_store" "$C"
has "the ledger is named" "installed_dir: '$T/ledger'" "$C"
[[ -e "$SECRET" ]] && bad "a token nobody asked for" || ok_ "no token made"
has "and it says so" "FAILS CLOSED" "$OUT"
hasnt "no word of the Updates tab" "Updates:" "$OUT"

echo "== just this box"
fresh; OUT="$(card --just-this-box)"; RC=$?
[[ $RC -eq 0 ]] && ok_ "it installs" || bad "rc=$RC: $OUT"
has "loopback" "host: 127.0.0.1" "$(cat "$CFG")"
TOKEN1="$(cat "$SECRET" 2>/dev/null)"
has "a token was made" '"observatory_token"' "$TOKEN1"
has "where the Updates tab is" "http://127.0.0.1:7777/viewer" "$OUT"
hasnt "...and no warning that it fails closed" "FAILS CLOSED" "$OUT"
grep -q '"just-this-box": *true' "$REC" && ok_ "the record remembers" || bad "not on the record: $(cat "$REC")"

OUT="$(card --just-this-box)"; RC=$?
[[ $RC -eq 0 && "$(cat "$SECRET")" == "$TOKEN1" ]] && ok_ "a reinstall keeps the token" || bad "rc=$RC, token now $(cat "$SECRET")"
has "...and says it did" "the one already in" "$OUT"

fresh; OUT="$(card --just-this-box --host 192.0.2.7)"
has "loopback beats --host" "host: 127.0.0.1" "$(cat "$CFG")"
has "...and says so" "--host 192.0.2.7 is not used" "$OUT"

echo "== behind a proxy"
fresh; OUT="$(card --just-this-box --corp)"; RC=$?
[[ $RC -eq 0 ]] && ok_ "it installs" || bad "rc=$RC: $OUT"
has "the corp extra" "PIP [[corp]]" "$OUT"
grep -A1 '^tls:' "$CFG" | grep -q 'trust_system_store: true' && ok_ "tls.trust_system_store" || bad "no tls block: $(cat "$CFG")"
grep -q '"corp": *true' "$REC" && ok_ "the record says corp, so the next service inherits it" || bad "record: $(cat "$REC")"

echo "== its PowerShell twin"
TWIN="$(tr -d '\r' < "$HERE/services/powershell/seren-observatory-setup.ps1")"
grep -qF '[switch] $JustThisBox' <<<"$TWIN" && grep -qF '[switch] $Corp' <<<"$TWIN" && ok_ "the same two switches" || bad "the twin lacks a switch"
grep -qE '\[string\] \$Repo +=  *""' <<<"$TWIN" && ok_ "PyPI unless told otherwise" || bad "the twin defaults to GitHub"

echo
echo "  $PASS passed, $FAILS failed"
exit $FAILS
