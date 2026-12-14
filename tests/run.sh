#!/usr/bin/env bash
# Splitwire engine tests. No NetworkManager and no root required: a fake
# nmcli/ip pair stands in for the real machine, and every assertion is made
# against the helper's JSON contract.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/bin/splitwire"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

chmod +x "$ROOT/tests/fixtures/nmcli" "$ROOT/tests/fixtures/ip"

export FAKE_LOG="$TMP/nmcli.log"
export FAKE_APPLIED=0
export FAKE_ADDRESS=""
export SPLITWIRE_STATE_DIR="$TMP/state"
export SPLITWIRE_NMCLI="$ROOT/tests/fixtures/nmcli"
export SPLITWIRE_IP="$ROOT/tests/fixtures/ip"
export SPLITWIRE_NO_PROBE=1
export SPLITWIRE_DNS_OVERRIDE=0

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf '  ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n%s\n' "$1" "${2:-}"; }

assert() {
  local label="$1" code="$2"
  if [ "$code" = "0" ]; then pass "$label"; else fail "$label" ""; fi
}

# Run a python assertion against JSON captured in $OUT.
assert_json() {
  local label="$1" expr="$2"
  if OUT="$OUT" python3 -c "import json,os,sys; d=json.loads(os.environ['OUT']); assert $expr, d" 2>/dev/null; then
    pass "$label"
  else
    fail "$label" "$(printf '%s' "$OUT" | head -c 800)"
  fi
}

assert_log() {
  local label="$1" expr="$2"
  if FAKE_LOG="$FAKE_LOG" python3 -c "
import json, os, sys
lines = [json.loads(line) for line in open(os.environ['FAKE_LOG']) if line.strip()]
assert $expr, lines
" 2>/dev/null; then
    pass "$label"
  else
    fail "$label" "$(cat "$FAKE_LOG")"
  fi
}

reset_log() { : > "$FAKE_LOG"; }

echo "splitwire engine tests"

# ---------------------------------------------------------------- validation

reset_log
OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 \
  --routes "10.0.0.0/8, 172.16.0.0/12" --dns 10.10.10.53 --dns-search corp.local --name lab)"
assert_json "split check is valid" "d['ok']"
assert_json "split infers /24 from the gateway" "d['derived']['prefix'] == 24"
assert_json "split never claims the default route" "d['derived']['neverDefault'] is True"
assert_json "split keeps the profile name namespaced" "d['derived']['profile'] == 'splitwire/lab'"
assert_json "split computes the usable range" "d['derived']['usableFirst'] == '10.10.10.1' and d['derived']['usableLast'] == '10.10.10.254'"
assert_json "split keeps gateway and DNS" "d['derived']['gateway'] == '10.10.10.1' and d['derived']['dns'] == ['10.10.10.53']"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5/24 --gateway 10.20.0.1)"
assert_json "rejects a gateway outside the subnet" "not d['ok'] and 'outside' in d['errors'][0]"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.0/24 --gateway 10.10.10.1)"
assert_json "rejects the network address" "not d['ok'] and 'network address' in d['errors'][0]"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --routes 0.0.0.0/0)"
assert_json "rejects 0.0.0.0/0 as a route" "not d['ok'] and 'default route' in d['errors'][0]"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --routes 192.168.0.0/16)"
assert_json "warns when a route shadows the Wi-Fi subnet" "any('overlaps' in w for w in d['warnings'])"

OUT="$("$BIN" check --iface enp7s0 --mode dhcp)"
assert_json "dhcp uses method auto" "d['derived']['method'] == 'auto'"
assert_json "dhcp takes the default route by default" "d['derived']['neverDefault'] is False"

OUT="$("$BIN" check --iface enp7s0 --mode dhcp --no-default)"
assert_json "dhcp can keep Wi-Fi as default" "d['derived']['neverDefault'] is True"

OUT="$("$BIN" check --iface enp7s0 --mode isolated --address 169.254.10.5)"
assert_json "isolated infers a link-local /16" "d['derived']['prefix'] == 16 and d['derived']['neverDefault'] is True"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5/24 --gateway 10.10.10.1 --dns not-an-ip)"
assert_json "rejects a bad DNS server" "not d['ok'] and 'DNS' in d['errors'][0]"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5/28 --gateway 10.10.10.1)"
assert_json "honours an explicit /28" "d['derived']['network'] == '10.10.10.0/28'"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 \
  --priority ethernet --dns 10.10.10.10 --dns-all)"
assert_json "split+ethernet takes the default route" "d['derived']['priority'] == 'ethernet' and d['derived']['neverDefault'] is False and d['derived']['metric'] == 100"
assert_json "split+ethernet plan names the default route" "any('default route' in p['title'] for p in d['plan'])"
assert_json "split+ethernet needs no DNS warning" "not any('DNS' in w for w in d['warnings'])"

OUT="$(SPLITWIRE_DNS_OVERRIDE=1 "$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --dns 10.10.10.10 --dns-all)"
assert_json "a system DNS override is reported" "any('global-dns' in w or 'system-wide DNS' in w for w in d['warnings'])"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --dns 10.10.10.10)"
assert_json "split DNS without a domain warns" "any('search domain' in w or 'route to a domain' in w for w in d['warnings'])"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --dns 10.10.10.10 --dns-search corp.local)"
assert_json "split DNS with a domain is clean" "not any('route to a domain' in w for w in d['warnings']) and d['derived']['dnsSearchEffective'] == ['corp.local']"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --dns 10.10.10.10 --dns-all)"
assert_json "split DNS with dns-all is clean" "d['derived']['dnsAll'] is True and not any('route to a domain' in w for w in d['warnings'])"
assert_json "dns-all becomes the ~. routing domain" "d['derived']['dnsSearchEffective'] == ['~.']"

OUT="$("$BIN" check --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 --dns 10.10.10.10 --dns-all --dns-search corp.local)"
assert_json "dns-all keeps the named domain beside ~." "d['derived']['dnsSearchEffective'] == ['corp.local', '~.']"

# ------------------------------------------------------------------ dry run

reset_log
OUT="$("$BIN" apply --dry-run --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1)"
assert_json "dry run is valid and not applied" "d['ok'] and d['applied'] is False and d['dryRun'] is True"
assert_log "dry run writes nothing" "not any(call[:2] in (['connection','add'], ['connection','modify'], ['connection','up']) for call in lines)"

# --------------------------------------------------------------------- apply

reset_log
export FAKE_ADDRESS="10.10.10.5/24"
export FAKE_APPLIED=1
OUT="$("$BIN" apply --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 \
  --routes 10.0.0.0/8 --dns 10.10.10.53 --dns-search corp.local --name test --progress)"
LAST="$(printf '%s\n' "$OUT" | tail -n 1)"
OUT="$LAST"
assert_json "apply succeeds" "d['ok'] and d['applied'] is True"
assert_json "apply verifies the address" "d['verify']['address'] is True"
assert_json "apply keeps the cable off the default route" "d['verify']['neverDefaultOk'] is True"
assert_json "apply reports step results" "len(d['steps']) >= 5 and all('status' in s for s in d['steps'])"
assert_log "apply adds the internal route" "any('+ipv4.routes' in call for call in lines)"
assert_log "apply activates the profile" "any(call[:3] == ['connection', 'up', 'splitwire/test'] for call in lines)"
if FAKE_LOG="$FAKE_LOG" python3 - <<'PY'
import json, os
lines = [json.loads(line) for line in open(os.environ["FAKE_LOG"]) if line.strip()]
calls = [
    call for call in lines
    if call[:3] == ["connection", "modify", "splitwire/test"] and "ipv4.never-default" in call
]
assert calls, "no modify call carried never-default"
call = calls[-1]
assert call[-2:] == ["ipv4.never-default", "yes"], call
assert call.index("ipv4.gateway") < call.index("ipv4.never-default"), call
PY
then
  pass "apply writes the never-default flag last"
else
  fail "apply writes the never-default flag last" "$(cat "$FAKE_LOG")"
fi
[ -f "$SPLITWIRE_STATE_DIR/last.json" ] && pass "apply saves a rollback point" || fail "apply saves a rollback point"
[ -f "$SPLITWIRE_STATE_DIR/profiles.json" ] && pass "apply records the intended mode" || fail "apply records the intended mode"
if python3 - "$SPLITWIRE_STATE_DIR/profiles.json" <<'PY'
import json, sys
meta = json.load(open(sys.argv[1]))
entry = next(iter(meta.values()))
assert entry["mode"] == "split", entry
assert entry["gateway"] == "10.10.10.1", entry
PY
then
  pass "metadata keeps the split gateway NetworkManager drops"
else
  fail "metadata keeps the split gateway NetworkManager drops" "$(cat "$SPLITWIRE_STATE_DIR/profiles.json" 2>/dev/null)"
fi

OUT="$("$BIN" snapshot --light)"
assert_json "snapshot exposes the rollback point" "d['rollback']['available'] is True"

# -------------------------------------------------------------------- revert

reset_log
export FAKE_APPLIED=0
OUT="$("$BIN" revert --progress | tail -n 1)"
assert_json "revert succeeds" "d['ok'] and d['reverted'] is True"
assert_log "revert deletes the created profile" "any(call[:2] == ['connection', 'delete'] for call in lines)"
[ ! -f "$SPLITWIRE_STATE_DIR/last.json" ] && pass "revert clears the rollback point" || fail "revert clears the rollback point"

# ------------------------------------------------------- priority + DNS pin

reset_log
OUT="$("$BIN" apply --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 \
  --priority ethernet --dns 10.10.10.53 --dns-all --name pinned --progress | tail -n 1)"
assert_json "pinned apply succeeds" "d['ok'] and d['derived']['priority'] == 'ethernet' and d['derived']['dnsAll'] is True"
if FAKE_LOG="$FAKE_LOG" python3 - <<'PY'
import json, os
lines = [json.loads(line) for line in open(os.environ["FAKE_LOG"]) if line.strip()]
calls = [
    call for call in lines
    if call[:3] == ["connection", "modify", "splitwire/pinned"] and "ipv4.never-default" in call
]
call = calls[-1]
assert call[call.index("ipv4.gateway") + 1] == "10.10.10.1", call
assert call[-2:] == ["ipv4.never-default", "no"], call
assert call[call.index("ipv4.route-metric") + 1] == "100", call
assert call[call.index("ipv4.dns-priority") + 1] == "-10", call
PY
then
  pass "pinned apply keeps the gateway, metric 100 and dns-priority -10"
else
  fail "pinned apply keeps the gateway, metric 100 and dns-priority -10" "$(cat "$FAKE_LOG")"
fi
if python3 - "$SPLITWIRE_STATE_DIR/profiles.json" <<'PY'
import json, sys
meta = json.load(open(sys.argv[1]))
entry = next(iter(meta.values()))
assert entry["priority"] == "ethernet", entry
assert entry["dnsAll"] is True, entry
assert entry["dns"] == ["10.10.10.53"], entry
PY
then
  pass "metadata stores priority, DNS and the dns-all flag"
else
  fail "metadata stores priority, DNS and the dns-all flag" "$(cat "$SPLITWIRE_STATE_DIR/profiles.json" 2>/dev/null)"
fi
if FAKE_LOG="$FAKE_LOG" python3 - <<'PY'
import json, os
lines = [json.loads(line) for line in open(os.environ["FAKE_LOG"]) if line.strip()]
calls = [
    call for call in lines
    if call[:3] == ["connection", "modify", "splitwire/pinned"] and "ipv4.dns-search" in call
]
call = calls[-1]
assert call[call.index("ipv4.dns-search") + 1] == "~.", call
PY
then
  pass "pinned apply writes the ~. routing domain"
else
  fail "pinned apply writes the ~. routing domain" "$(cat "$FAKE_LOG")"
fi

reset_log
OUT="$("$BIN" apply --iface enp7s0 --mode split --address 10.10.10.5 --gateway 10.10.10.1 \
  --dns 10.10.10.53 --dns-search corp.local --name domained 2>&1 | tail -n 1)"
assert_json "domained apply succeeds" "d['ok'] and d['derived']['dnsSearchEffective'] == ['corp.local']"
if FAKE_LOG="$FAKE_LOG" python3 - <<'PY'
import json, os
lines = [json.loads(line) for line in open(os.environ["FAKE_LOG"]) if line.strip()]
calls = [
    call for call in lines
    if call[:3] == ["connection", "modify", "splitwire/domained"] and "ipv4.dns-search" in call
]
call = calls[-1]
assert call[call.index("ipv4.dns-search") + 1] == "corp.local", call
PY
then
  pass "named domain apply writes only that domain"
else
  fail "named domain apply writes only that domain" "$(cat "$FAKE_LOG")"
fi
"$BIN" revert >/dev/null
if python3 - "$SPLITWIRE_STATE_DIR/profiles.json" <<'PY'
import json, sys
meta = json.load(open(sys.argv[1]))
entry = next(iter(meta.values()))
assert entry["gateway"] == "10.10.10.1", entry
PY
then
  pass "metadata keeps the split gateway NetworkManager would drop"
else
  fail "metadata keeps the split gateway NetworkManager would drop" "$(cat "$SPLITWIRE_STATE_DIR/profiles.json" 2>/dev/null)"
fi
"$BIN" revert >/dev/null 2>&1 || true

# ----------------------------------------------------------------- switching

export FAKE_EXISTING=1
reset_log
OUT="$("$BIN" activate --name splitwire/test)"
assert_json "activate succeeds" "d['ok'] and d['activated'] is True"
assert_log "activate brings the profile up" "any(call[:3] == ['connection', 'up', 'splitwire/test'] for call in lines)"
assert_log "activate makes it the preferred profile" "any(call[:3] == ['connection', 'modify', 'splitwire/test'] and 'connection.autoconnect' in call for call in lines)"

set +e
OUT="$("$BIN" activate --name 'Wired connection 1')"
RC=$?
set -e
assert_json "activate refuses foreign profiles" "not d['ok']"
[ "$RC" = 2 ] && pass "activate exits 2 for foreign profiles" || fail "activate exits 2 for foreign profiles" "rc=$RC"
unset FAKE_EXISTING

# ------------------------------------------------------------ internet mode

reset_log
OUT="$("$BIN" apply --iface enp7s0 --mode internet --address 192.168.50.20/24   --gateway 192.168.50.1 --dns 1.1.1.1 --name inet --progress | tail -n 1)"
assert_json "internet apply succeeds" "d['ok'] and d['derived']['mode'] == 'internet'"
if FAKE_LOG="$FAKE_LOG" python3 - <<'PY'
import json, os
lines = [json.loads(line) for line in open(os.environ["FAKE_LOG"]) if line.strip()]
calls = [
    call for call in lines
    if call[:3] == ["connection", "modify", "splitwire/inet"] and "ipv4.never-default" in call
]
call = calls[-1]
assert call[call.index("ipv4.gateway") + 1] == "192.168.50.1", call
assert call[-2:] == ["ipv4.never-default", "no"], call
PY
then
  pass "internet apply keeps the gateway and the default route"
else
  fail "internet apply keeps the gateway and the default route" "$(cat "$FAKE_LOG")"
fi
"$BIN" revert >/dev/null

# -------------------------------------------------------------------- doctor

OUT="$("$BIN" doctor)"
assert_json "doctor reports checks" "len(d['checks']) >= 5 and all('status' in c for c in d['checks'])"
assert_json "doctor finds no error" "d['ok'] is True"

# ------------------------------------------------------------------- summary

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
