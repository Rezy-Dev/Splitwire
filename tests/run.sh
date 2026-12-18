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

OUT="$("$BIN" check --iface enp7s0 --mode split --address 192.168.1.5 --gateway 192.168.1.254)"
assert_json "warns when the ethernet subnet overlaps the Wi-Fi subnet" "d['ok'] and any('overlaps' in w and 'wlp0s20f3' in w for w in d['warnings'])"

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
STATE_DIR_MODE="$(stat -c %a "$SPLITWIRE_STATE_DIR")"
[ "$STATE_DIR_MODE" = "700" ] && pass "state directory is private" || fail "state directory is private" "$STATE_DIR_MODE"
BAD_STATE_PERMS="$(find "$SPLITWIRE_STATE_DIR" -maxdepth 1 -type f ! -perm 0600 -printf '%f:%m ' 2>/dev/null)"
[ -z "$BAD_STATE_PERMS" ] && pass "state files are private" || fail "state files are private" "$BAD_STATE_PERMS"
if python3 - "$BIN" <<'PY'
import runpy, sys
mod = runpy.run_path(sys.argv[1])
clean = mod["redact_secrets"]({"password": "x", "nested": {"psk": "y", "ssid": "ok"}, "items": [{"secret": "z"}]})
assert clean == {"password": "[redacted]", "nested": {"psk": "[redacted]", "ssid": "ok"}, "items": [{"secret": "[redacted]"}]}
PY
then
  pass "helper log redacts secret keys"
else
  fail "helper log redacts secret keys"
fi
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

mkdir -p "$TMP/nm-conf" "$TMP/resolved.d"
printf '[global-dns]\n[global-dns-domain-*]\nservers=9.9.9.9, 1.1.1.1\n' > "$TMP/nm-conf/99-test.conf"
OUT="$(SPLITWIRE_DNS_OVERRIDE=1 SPLITWIRE_NM_CONF_DIR="$TMP/nm-conf" \
  SPLITWIRE_RESOLVED_CONF="$TMP/resolved.conf" SPLITWIRE_RESOLVED_CONF_DIR="$TMP/resolved.d" \
  "$BIN" snapshot --light)"
assert_json "snapshot reports active global DNS override servers" "d['dns']['servers'] == ['9.9.9.9', '1.1.1.1']"

printf '[Resolve]\nDNS=8.8.8.8#dns.google 8.8.4.4\n' > "$TMP/resolved.conf"
OUT="$(SPLITWIRE_DNS_OVERRIDE=1 SPLITWIRE_NM_CONF_DIR="$TMP/empty-nm" \
  SPLITWIRE_RESOLVED_CONF="$TMP/resolved.conf" SPLITWIRE_RESOLVED_CONF_DIR="$TMP/resolved.d" \
  "$BIN" snapshot --light)"
assert_json "snapshot falls back to systemd-resolved global DNS" "d['dns']['servers'] == ['8.8.8.8', '8.8.4.4']"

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

reset_log
OUT="$("$BIN" apply --iface enp7s0 --mode dhcp --name dhcptest --progress | tail -n 1)"
assert_json "dhcp apply succeeds with a leased address" "d['ok'] and d['derived']['method'] == 'auto' and d['verify']['address'] is True"
assert_json "dhcp apply reports a verified step" "d['steps'][-1]['status'] == 'ok'"
"$BIN" revert >/dev/null

# ------------------------------------------------------------------ fallback

reset_log
export FAKE_NO_DEFAULT=1 FAKE_RADIO_DISABLED=1 FAKE_FALLBACK_PROFILE=1
OUT="$("$BIN" snapshot --light)"
assert_json "snapshot without --fallback is read-only when no default route exists" "d['fallback']['needed'] is False and d['default'] is None"
assert_log "snapshot without --fallback does not touch the wifi radio" "not any(call[:2] == ['radio', 'wifi'] for call in lines)"

reset_log
export FAKE_DEFAULT_FILE="$TMP/default-restored"
rm -f "$FAKE_DEFAULT_FILE"
OUT="$("$BIN" snapshot --light --fallback)"
assert_json "fallback enables wifi radio and restores a default route" "d['ok'] and d['fallback']['needed'] is True and d['fallback']['ok'] is True and 'wifi-radio-on' in d['fallback']['actions'] and d['default']['dev'] == 'wlp0s20f3'"
assert_log "fallback turns the wifi radio on" "any(call[:3] == ['radio', 'wifi', 'on'] for call in lines)"
unset FAKE_NO_DEFAULT FAKE_RADIO_DISABLED FAKE_FALLBACK_PROFILE FAKE_DEFAULT_FILE

# --------------------------------------------------------------------- wifi

reset_log
OUT="$("$BIN" wifi-scan)"
assert_json "wifi scan lists networks and the connected device" "d['ok'] and len(d['devices']) >= 1 and len(d['networks']) >= 3"
assert_json "wifi scan includes hidden access points" "any(n['hidden'] and n['ssid'] == '' and n['bssid'] for n in d['networks'])"
assert_json "wifi scan reports the connected SSID and address" "any(dev['connected'] and dev['ssid'] == 'corp-wifi' and dev['ipv4'] for dev in d['devices'])"
assert_json "wifi scan reports active BSSID, channel, band and signal" "d['devices'][0]['bssid'] == 'AA:BB:CC:00:00:01' and d['devices'][0]['channel'] == '36' and d['devices'][0]['band'] == '5 GHz' and d['devices'][0]['frequency'] == '5180 MHz' and d['devices'][0]['signal'] == 82 and d['devices'][0]['rate'] == '270 Mbit/s'"
assert_json "wifi scan reports IPv6 address/gateway/DNS" "d['devices'][0]['ipv6'][0] == '2001:db8::160/64' and d['devices'][0]['ipv6Primary'] == '2001:db8::160/64' and d['devices'][0]['gateway6'] == 'fe80::1' and d['devices'][0]['dns6'] == ['2606:4700:4700::1111', '2606:4700:4700::1001']"
assert_json "wifi scan marks the open network" "any(n['ssid'] == 'lab-open' and n['security'] == '' for n in d['networks'])"
assert_json "wifi scan lists saved Splitwire wifi profiles" "any(p['name'] == 'splitwire/wifi-demo' and p['hidden'] is True and p['mode'] == 'static' and p['address'] == '10.50.0.20/24' and p['dns'] == ['10.50.0.53'] for p in d['profiles'])"
assert_json "wifi scan lists all saved wifi profiles including non-Splitwire" "any(p['name'] == 'ew_wl_5' and p.get('managed') is False for p in d['profiles'])"

reset_log
OUT="$(printf 'correcthorse\n' | "$BIN" wifi-apply --iface wlp0s20f3 --ssid ew_wl_5 --security wpa-psk \
  --password-stdin --profile ew_wl_5 --hidden --mode dhcp --routes '10.88.0.0/16 192.168.1.254')"
assert_json "wifi-apply --profile edits an existing non-Splitwire profile in place" "d['ok'] and d['applied'] is True and d['profile'] == 'ew_wl_5' and d['derived']['existing'] is True"
assert_log "in-place edit modifies the original profile" "any(call[:3] == ['connection', 'modify', 'ew_wl_5'] for call in lines)"

reset_log
OUT="$("$BIN" wifi-connect --name splitwire/wifi-demo)"
assert_json "wifi-connect activates an existing saved wifi profile" "d['ok'] and d.get('activated') is True and d.get('profile') == 'splitwire/wifi-demo'"
assert_log "wifi-connect brings the saved profile up" "any(call[:3] == ['connection', 'up', 'splitwire/wifi-demo'] for call in lines)"
reset_log
OUT="$("$BIN" wifi-revert)"
assert_json "wifi-connect can be reverted" "d['ok'] and d['reverted'] is True and d.get('wifiAction') == 'wifi-connect'"
assert_log "wifi-connect revert restores previous wifi" "any(call[:3] == ['connection', 'up', 'ew_wl_5'] for call in lines)"

reset_log
OUT="$("$BIN" wifi-profile --name ew_wl_5)"
assert_json "wifi-profile returns saved config with password" "d['ok'] and d['profile']['name'] == 'ew_wl_5' and d['profile']['password'] == 'test-secret' and d['profile'].get('managed') is False"
assert_log "wifi-profile reads the saved secret" "any('--show-secrets' in call for call in lines)"

reset_log
OUT="$("$BIN" wifi-delete --name ew_wl_5)"
assert_json "wifi-delete removes a saved wifi profile" "d['ok'] and d.get('deleted') is True and d.get('profile') == 'ew_wl_5'"
assert_log "wifi-delete deletes the exact profile" "any(call[:3] == ['connection', 'delete', 'ew_wl_5'] for call in lines)"

reset_log
OUT="$("$BIN" wifi-scan --cached)"
assert_json "cached wifi scan returns networks" "d['ok'] and len(d['networks']) >= 3"
assert_log "cached wifi scan avoids a rescan" "any('--rescan' in call and call[call.index('--rescan') + 1] == 'no' for call in lines)"

reset_log
OUT="$("$BIN" wifi-scan --cached --no-profiles)"
assert_json "cached scan can skip saved-profile details" "d['ok'] and len(d['devices']) >= 1 and d['profiles'] == []"

reset_log
OUT="$(FAKE_IPV6_LL=1 "$BIN" snapshot --light)"
assert_json "link-local-only Ethernet keeps its IPv6 primary" "any(i['name'] == 'enp7s0' and i['ipv6'] == ['fe80::dead:beef/64'] and i['ipv6Primary'] == 'fe80::dead:beef/64' for i in d['interfaces'])"

OUT="$(printf 'hidden-pass\n' | "$BIN" wifi-apply --dry-run --iface wlp0s20f3 --ssid hidden-office \
  --security wpa-psk --password-stdin --hidden --mode static \
  --address 10.50.0.20/24 --gateway 10.50.0.1 --dns 10.50.0.53)"
assert_json "hidden static wifi validates" "d['ok'] and d['derived']['hidden'] is True and d['derived']['method'] == 'manual' and d['derived']['address'] == '10.50.0.20/24' and d['derived']['gateway'] == '10.50.0.1'"
assert_json "hidden static wifi stores DNS" "d['derived']['dns'] == ['10.50.0.53']"
assert_json "dry run is not applied" "d['dryRun'] is True and d['applied'] is False"

OUT="$(printf 'hidden-pass\n' | "$BIN" wifi-apply --dry-run --iface wlp0s20f3 --ssid hidden-office \
  --security wpa-psk --password-stdin --hidden --mode static \
  --address 10.50.0.20/24 --gateway 10.50.0.1 --dns 10.50.0.53 \
  --routes 10.20.0.0/16 --dns-search corp.local --dns-all --never-default --metric 600)"
assert_json "wifi apply supports routes, DNS domain and no-default" "d['ok'] and d['derived']['routes'] == ['10.20.0.0/16 10.50.0.1'] and d['derived']['dnsSearchEffective'] == ['corp.local', '~.'] and d['derived']['neverDefault'] is True and d['derived']['metric'] == 600"

reset_log
OUT="$(printf 'correcthorse\n' | "$BIN" wifi-apply --iface wlp0s20f3 --ssid demo --security wpa-psk \
  --keep-password --hidden --mode dhcp --name wifi-demo)"
assert_json "existing wifi profile update can keep saved password" "d['ok'] and d['derived']['existing'] is True and d['derived']['keepPassword'] is True"
assert_log "keep-password skips connection edit" "not any(call[:2] == ['connection', 'edit'] for call in lines)"

OUT="$(printf 'short\n' | "$BIN" wifi-apply --dry-run --ssid hidden-office --password-stdin || true)"
assert_json "rejects a short wifi password" "not d['ok'] and 'password' in d['errors'][0].lower()"

OUT="$(printf 'good\tpass123\n' | "$BIN" wifi-apply --dry-run --ssid hidden-office --password-stdin || true)"
assert_json "rejects wifi password control characters" "not d['ok'] and 'control characters' in d['errors'][0]"

OUT="$("$BIN" wifi-apply --dry-run --ssid bad-static --security none --mode static \
  --address 10.0.0.5/24 --gateway 10.0.1.1 || true)"
assert_json "rejects a wifi gateway outside the subnet" "not d['ok'] and 'outside' in d['errors'][0]"

reset_log
OUT="$(printf 'hidden-pass\n' | "$BIN" wifi-apply --iface wlp0s20f3 --ssid hidden-office \
  --security wpa-psk --password-stdin --hidden --mode static \
  --address 10.50.0.20/24 --gateway 10.50.0.1 --dns 10.50.0.53 --name hidden-lab)"
assert_json "hidden static wifi apply succeeds" "d['ok'] and d['applied'] is True and d['profile'] == 'splitwire/hidden-lab'"
assert_log "wifi apply marks the profile hidden" "any(call[:3] == ['connection', 'modify', 'splitwire/hidden-lab'] and '802-11-wireless.hidden' in call and call[call.index('802-11-wireless.hidden') + 1] == 'yes' for call in lines)"
assert_log "wifi apply writes the static address and gateway" "any(call[:3] == ['connection', 'modify', 'splitwire/hidden-lab'] and 'ipv4.method' in call and call[call.index('ipv4.method') + 1] == 'manual' and call[call.index('ipv4.addresses') + 1] == '10.50.0.20/24' and call[call.index('ipv4.gateway') + 1] == '10.50.0.1' for call in lines)"
assert_log "wifi apply sets the WPA key management" "any(call[:3] == ['connection', 'modify', 'splitwire/hidden-lab'] and '802-11-wireless-security.key-mgmt' in call and call[call.index('802-11-wireless-security.key-mgmt') + 1] == 'wpa-psk' for call in lines)"
assert_log "wifi apply keeps the password out of nmcli argv" "not any('hidden-pass' in arg for call in lines for arg in call)"
assert_log "wifi apply writes the password through connection edit" "any(call[:2] == ['connection', 'edit'] for call in lines)"
assert_log "wifi apply activates the profile" "any(call[:3] == ['connection', 'up', 'splitwire/hidden-lab'] for call in lines)"
SECRET_LEAKS="$(grep -RIl 'hidden-pass' "$SPLITWIRE_STATE_DIR" 2>/dev/null || true)"
[ -z "$SECRET_LEAKS" ] && pass "wifi password is not written to state files" || fail "wifi password is not written to state files" "$SECRET_LEAKS"

reset_log
OUT="$("$BIN" wifi-revert)"
assert_json "wifi revert removes a newly created profile" "d['ok'] and d['reverted'] is True and d.get('wifiAction') == 'wifi-apply' and any(s['title'] == 'Remove splitwire/hidden-lab' for s in d['steps'])"
assert_log "wifi revert deletes the created profile" "any(call[:3] == ['connection', 'delete', 'splitwire/hidden-lab'] for call in lines)"
assert_log "wifi revert reactivates previous wifi" "any(call[:3] == ['connection', 'up', 'ew_wl_5'] for call in lines)"

: > "$TMP/ca.pem"
: > "$TMP/client.pem"
: > "$TMP/key.pem"

OUT="$(printf 'corp-pass-1\n' | "$BIN" wifi-apply --dry-run --ssid hidden-corp --security wpa-eap --hidden \
  --eap peap --identity alice --password-stdin --ca-cert "$TMP/ca.pem" --domain-suffix-match corp.example.com)"
assert_json "hidden enterprise PEAP validates" "d['ok'] and d['derived']['security'] == 'wpa-eap' and d['derived']['eap'] == 'peap' and d['derived']['identity'] == 'alice' and d['derived']['systemCaCerts'] is True and d['derived']['phase2Auth'] == 'mschapv2'"

OUT="$(printf 'corp-pass-1\n' | "$BIN" wifi-apply --dry-run --ssid hidden-corp --security wpa-eap --hidden \
  --eap peap --identity alice --password-stdin --no-system-ca-certs || true)"
assert_json "enterprise requires a CA trust anchor" "not d['ok'] and 'CA certificate' in d['errors'][0]"

reset_log
OUT="$(printf 'corp-pass-1\n' | "$BIN" wifi-apply --ssid hidden-corp --security wpa-eap --hidden \
  --eap peap --identity alice --password-stdin --ca-cert "$TMP/ca.pem" \
  --domain-suffix-match corp.example.com --name hidden-eap)"
assert_json "hidden enterprise PEAP apply succeeds" "d['ok'] and d['applied'] is True and d['profile'] == 'splitwire/hidden-eap'"
assert_log "enterprise apply writes 802.1X fields" "any(call[:3] == ['connection', 'modify', 'splitwire/hidden-eap'] and '802-11-wireless-security.key-mgmt' in call and call[call.index('802-11-wireless-security.key-mgmt') + 1] == 'wpa-eap' and '802-1x.eap' in call and call[call.index('802-1x.eap') + 1] == 'peap' and '802-1x.identity' in call and call[call.index('802-1x.identity') + 1] == 'alice' for call in lines)"
assert_log "enterprise apply keeps password out of argv" "not any('corp-pass-1' in arg for call in lines for arg in call)"
assert_log "enterprise apply writes password through connection edit" "any(call[:2] == ['connection', 'edit'] for call in lines)"
SECRET_LEAKS="$(grep -RIl 'corp-pass-1' "$SPLITWIRE_STATE_DIR" 2>/dev/null || true)"
[ -z "$SECRET_LEAKS" ] && pass "enterprise password is not written to state files" || fail "enterprise password is not written to state files" "$SECRET_LEAKS"

reset_log
OUT="$("$BIN" wifi-revert)"
assert_json "enterprise revert removes a newly created profile" "d['ok'] and d['reverted'] is True and any(s['title'] == 'Remove splitwire/hidden-eap' for s in d['steps'])"

OUT="$(printf 'key-pass\n' | "$BIN" wifi-apply --dry-run --ssid hidden-tls --security wpa-eap --hidden \
  --eap tls --identity alice --client-cert "$TMP/client.pem" --private-key "$TMP/key.pem" \
  --private-key-password-stdin)"
assert_json "hidden enterprise TLS validates" "d['ok'] and d['derived']['eap'] == 'tls' and d['derived']['clientCert'].endswith('client.pem') and d['derived']['phase2Auth'] == ''"

OUT="$("$BIN" wifi-apply --dry-run --ssid hidden-tls --security wpa-eap --hidden \
  --eap tls --identity alice --client-cert "$TMP/missing.pem" --private-key "$TMP/key.pem" || true)"
assert_json "enterprise TLS rejects missing client cert" "not d['ok'] and 'client certificate' in d['errors'][0].lower()"

reset_log
export FAKE_UP_ERROR="Error: Connection activation failed: Secrets were required, but not provided"
OUT="$(printf 'correcthorse\n' | "$BIN" wifi-apply --ssid badpass --security wpa-psk --password-stdin --mode dhcp --name badpass || true)"
unset FAKE_UP_ERROR
assert_json "maps a wrong wifi password to a clear error" "not d['ok'] and 'wrong password' in d['errors'][0].lower()"
assert_log "a failed new wifi profile is removed" "any(call[:2] == ['connection', 'delete'] for call in lines)"

OUT="$("$BIN" wifi-ip --dry-run --iface wlp0s20f3 --mode static --address 192.168.1.50/24 \
  --gateway 192.168.1.254 --dns 1.1.1.1)"
assert_json "wifi ip dry run targets the active connection" "d['ok'] and d['derived']['connection'] == 'ew_wl_5' and d['derived']['address'] == '192.168.1.50/24' and d['applied'] is False"

reset_log
OUT="$("$BIN" wifi-ip --iface wlp0s20f3 --mode static --address 192.168.1.50/24 \
  --gateway 192.168.1.254 --dns 1.1.1.1)"
assert_json "wifi ip edits the active connection" "d['ok'] and d['applied'] is True and d['profile'] == 'ew_wl_5'"
assert_log "wifi ip writes static addressing" "any(call[:3] == ['connection', 'modify', 'ew_wl_5'] and call[call.index('ipv4.method') + 1] == 'manual' and call[call.index('ipv4.addresses') + 1] == '192.168.1.50/24' and call[call.index('ipv4.gateway') + 1] == '192.168.1.254' for call in lines)"
assert_log "wifi ip reapplies the interface" "any(call[:3] == ['device', 'reapply', 'wlp0s20f3'] for call in lines)"

reset_log
OUT="$("$BIN" wifi-ip --iface wlp0s20f3 --mode dhcp)"
assert_json "wifi ip can return the connection to DHCP" "d['ok'] and d['applied'] is True and d['derived']['method'] == 'auto'"
assert_log "wifi ip clears static values for DHCP" "any(call[:3] == ['connection', 'modify', 'ew_wl_5'] and call[call.index('ipv4.method') + 1] == 'auto' and call[call.index('ipv4.addresses') + 1] == '' for call in lines)"

reset_log
OUT="$("$BIN" wifi-revert)"
assert_json "wifi revert restores previous IPv4 edit" "d['ok'] and d['reverted'] is True and d.get('wifiAction') == 'wifi-ip'"
assert_log "wifi revert rewrites the previous profile settings" "any(call[:3] == ['connection', 'modify', 'ew_wl_5'] for call in lines)"
assert_log "wifi revert reapplies the interface" "any(call[:3] == ['device', 'reapply', 'wlp0s20f3'] for call in lines)"

# ------------------------------------------------------------------ metered

export FAKE_USB_TETHER=1
OUT="$("$BIN" snapshot --light)"
assert_json "snapshot detects USB tether and metered link" "any(i['usbTether'] is True and i['metered'] is True and i['driver'] == 'rndis_host' for i in d['interfaces'])"
OUT="$("$BIN" doctor)"
assert_json "doctor reports a metered link warning and tether label" "any(c['id'] == 'metered' and c['status'] == 'warn' and 'USB tether' in c['detail'] for c in d['checks']) and any(c['id'] == 'interfaces' and '(USB tether)' in c['detail'] and '(metered)' in c['detail'] for c in d['checks'])"
unset FAKE_USB_TETHER

# -------------------------------------------------------------------- doctor

OUT="$("$BIN" doctor)"
assert_json "doctor reports checks" "len(d['checks']) >= 5 and all('status' in c for c in d['checks'])"
assert_json "doctor finds no error" "d['ok'] is True"

OUT="$(FAKE_TWO_DEFAULTS=1 "$BIN" doctor)"
assert_json "doctor accepts distinct default metrics" "any(c['id'] == 'defaults' and c['status'] == 'ok' and c['hint'] == '' and '100' in c['detail'] and '600' in c['detail'] for c in d['checks'])"

# ------------------------------------------------------------------- summary

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
