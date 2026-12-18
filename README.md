# Description

Splitwire is an Omarchy bar plugin for dual-network field work. Wi-Fi keeps the
internet while the ethernet cable carries internal routes, or the cable takes
over as the default route, or it runs isolated with no gateway at all. Static
and DHCP addressing, DNS, automatic subnet detection, live validation and a
one-click rollback are stored as NetworkManager profiles, so the setup survives
a replug and a reboot. Saved profiles switch with one click and can be deleted
without leaving the panel. A dedicated Wi-Fi page handles hidden SSIDs,
WPA/WPA2/WPA3 Personal and WPA2/WPA3 Enterprise networks, saved Wi-Fi profiles
and live IPv4/IPv6 link details. Android USB tethering (RNDIS) is detected as
an Ethernet interface and shown as USB tether / metered.

# Installation

```bash
git clone git@github.com:Rezy-Dev/Splitwire.git
cd Splitwire
./install.sh
```

The installer copies the plugin to `~/.config/omarchy/plugins/rezydev.splitwire`,
validates it, and puts the widget on the bar. If the glyph does not appear,
run `omarchy-shell shell reloadPlugins`.

To update later, from the same checkout:

```bash
./update.sh
```

# Guide

## Main panel layout

Top to bottom, the Ethernet page shows: header, **WI-FI** launcher card,
fallback banner, saved profiles, **MODE** cards, **ETHERNET** interface selector
(with IPv4/IPv6 address toggle), then the Ethernet Address/Gateway/Priority/
Internal/DNS/Profile form, Apply/Restore actions, and the **ACTIVE ROUTING**
footer. The footer DNS row shows IPv4 by default with an IPv6 toggle.

## The four modes

| Mode | Address | Default route | Use it for |
|---|---|---|---|
| **Split** | static | Wi-Fi keeps it | Wi-Fi internet + cable for internal networks |
| **Internet** | static | cable takes it | the cable is the uplink |
| **Isolated** | static, no gateway | none | one device, a switch, an appliance |
| **Automatic** | DHCP | optional | the network hands out a lease |

**Split** is the field-work mode, and it carries a priority:

- **Wi-Fi** (default) — Wi-Fi keeps the default route; the cable carries its own
  subnet and the Internal routes.
- **Ethernet** — the cable takes the default route (metric 100); the Internal
  routes stay, and Wi-Fi becomes the fallback. Use it when the cable is the
  internet uplink but you still want the internal ranges pinned.

Either way the profile is one stable NetworkManager connection; switching
priority rewrites `ipv4.never-default`, the gateway and the metric.

**Internet** puts the default route on the cable. Everything follows the cable,
including DNS that arrives over it. Use this when the ethernet port is the
actual uplink.

**Isolated** gives the port an address with no gateway and no extra routes. It
is for plugging directly into a device: an iDRAC, a switch, a camera, another
laptop. Only the connected subnet is reachable.

**Automatic** takes a DHCP lease. With **Keep Wi-Fi as default** on, it behaves
like Split but with a leased address and no static routes.

## Address, prefix and gateway

Type a plain IPv4 address and Splitwire infers the subnet from the gateway:

| Address | Gateway | Inferred |
|---|---|---|
| `10.10.10.5` | `10.10.10.1` | `/24` |
| `10.10.5.5` | `10.10.10.1` | `/16` |
| `10.5.5.5` | `10.10.10.1` | `/8` |
| `169.254.10.5` | — | `/16` |

Override it with the prefix dropdown, or type the address with a prefix
(`10.10.10.5/28`). The hint under the field shows the resulting network and
usable host range.

Rules:

- The gateway must be inside the subnet for `/30` or wider.
- `/31` expects the other address of the pair as the gateway.
- `/32` is a single host and may use an off-subnet gateway.
- Network and broadcast addresses are rejected.
- The connected subnet route (`10.10.10.0/24 dev enp7s0`) is added
  automatically. You never list it yourself.

## Internal routes

**This field is optional.** It is only for networks that sit *behind* the
gateway and are not the cable's own subnet.

```
Your address:  10.10.10.5/24
Gateway:       10.10.10.1
Internal:      10.20.0.0/16
```

That produces:

```
10.10.10.0/24 dev enp7s0            ← automatic (connected)
10.20.0.0/16 via 10.10.10.1 dev enp7s0   ← from Internal
```

The gateway does **not** push routes to your machine. It can forward between
networks, but your host still needs a route that says “send `10.20.0.0/16` to
`10.10.10.1`.” In Split mode there is no default route, so without an Internal
entry that traffic goes out Wi-Fi or nowhere.

When to use it:

| Target | Internal entry |
|---|---|
| `10.10.10.50` (same subnet as the cable) | none |
| `10.20.5.20` behind the gateway | `10.20.0.0/16` |
| Several routed ranges | `10.20.0.0/16, 172.16.5.0/24` |
| A specific next hop | `10.20.0.0/16 10.10.10.254` |

Rules:

- `0.0.0.0/0` is rejected here. Use **Internet** mode instead.
- An entry that overlaps the Wi-Fi subnet produces a warning, because it can
  blackhole internet traffic. Prefer the narrowest range you actually need.
- In **Internet** mode the default route covers everything, so Internal is not
  used.
- In **Isolated** mode there is no gateway, so only the connected subnet works.
- The list is stored in the NetworkManager profile and comes back after a
  replug or reboot.

## DNS

Optional. The server(s) go on the cable's profile; comma-separate several. How
they are used is decided by two things:

**Domain** — the zone this resolver answers for. Queries for that zone go to
this server; everything else keeps Wi-Fi DNS.

```
DNS:     10.10.10.10
Domain:  corp.local
```

`ping dc01` still uses Wi-Fi DNS, `ping dc01.corp.local` and `dig host.corp.local`
go to `10.10.10.10` over the cable. This is split DNS, and it works even though
the cable has no default route — NetworkManager registers the server against
that domain on the link. That registration is what makes the server usable at
all: **a DNS server with no domain and no all-lookups is never used.**

**Use this DNS for all lookups** — every query goes to this server through the
cable, with Wi-Fi DNS bypassed. The profile stores the routing domain `~.`,
which NetworkManager forwards to the resolver:

```
DNS:     10.10.10.10
All lookups: on
```

Use it when the client's resolver also answers internet names, or when internal
names have no predictable suffix. Leave it off when the resolver is internal
only, or browsing breaks as soon as it goes through the cable.

### Omarchy's system DNS overrides profiles

`omarchy dns Cloudflare|Google|AliDNS` does two things that break per-profile
DNS:

1. it writes NetworkManager's global-dns wildcard, which **replaces every
   connection's DNS**, and
2. it walks every ethernet and Wi-Fi profile and rewrites `ipv4.dns`.

That is why a client DNS looks saved but does nothing. Splitwire detects both:

- **Saved profile DNS was changed** — detected as drift, repaired automatically
  when the panel refreshes, when the profile is activated, and on every Apply.
- **A global override is active** — the DNS block shows a warning and a
  **Hand DNS back to connections** button. It runs `omarchy dns DHCP` (the
  supported, passwordless switch), then puts your saved profile DNS back.

To do it from the CLI:

```bash
./bin/splitwire dns-handoff
./bin/splitwire doctor          # reports the override and any drift
```

If you want Cloudflare back afterwards, `omarchy dns Cloudflare` — and expect
the same warning until you hand DNS back again.

## Wi-Fi

The main panel has a compact **WI-FI** entry showing the active network and
its address. Click it and the same panel flips to a dedicated Wi-Fi page with
the same width, card size and scroll behaviour; the back button returns.

The Wi-Fi page has these parts:

- **Current connection** — active SSID, IPv4 address, gateway, DNS and
  DHCP/static mode, plus **Advanced settings** for the full live link details
  (SSID, BSSID, channel, band/frequency, signal, security, rate,
  interface/MAC, profile, IP, gateway, DNS, addressing) with an IPv4/IPv6
  toggle, an IPv4 editor, and a guarded **Disconnect**.
- **Available networks** — every other scanned network, including hidden
  access points (shown as **Hidden network** with their BSSID), sorted by
  signal with the connected network kept out of the list because it already
  has the current-connection card. Clicking any network opens the connect form.
- **Add hidden network** — opens the same form with the SSID blank and
  **Hidden network** enabled, so an unbroadcast SSID can be joined directly.
- **Saved Wi-Fi profiles** — every saved Wi-Fi profile for the selected
  adapter (Splitwire-managed `splitwire/*` and existing NetworkManager
  profiles), with one-click **Switch**, click-to-edit, and confirm-to-**Delete**
  (including active profiles).
- **More Splitwire Wi-Fi controls** — Internal routes, DNS domain/all-lookups,
  do-not-claim-default toggle, profile label/autoconnect, keep saved password
  when editing, and **Restore previous Wi-Fi action** for apply/IPv4/disconnect.
- **Active routing footer** — default path, active routes and DNS stay in sync
  with the live snapshot; the DNS row shows IPv4 by default with an IPv6 toggle.

The connect form accepts SSID, hidden mode, security and a passphrase:

| Security | Use it for |
|---|---|
| **WPA/WPA2/WPA3 Personal** | WPA-PSK, WPA2-PSK and transition networks |
| **WPA3 Personal (SAE)** | WPA3-only networks (`sae`) |
| **WPA2/WPA3 Enterprise (802.1X)** | PEAP, TTLS or EAP-TLS with identity, CA/domain verification and optional client certificate |
| **Open (no password)** | Captive portals and open networks |

WEP and OWE (Enhanced Open) are not exposed in the Splitwire form yet; manage
those legacy/opportunistic networks with NetworkManager or Omarchy tools for now.

Enterprise connections also work for hidden SSIDs. The form supports:

- **PEAP** and **TTLS** with identity, optional anonymous identity, phase 2 auth and 802.1X password.
- **EAP-TLS** with client certificate, private key and optional key password.
- CA certificate path, system CA store toggle, and optional domain suffix match.

Passwords and private-key passwords are passed over stdin to the helper and
`nmcli connection edit`, so they never appear in a process command line or
state log. Enterprise profiles with a missing CA trust anchor are rejected
unless the system CA store is enabled or a CA certificate is supplied.

IPv4 is **Automatic (DHCP)** by default. Choose **Static IP** to set an
address (with optional `/prefix`; inferred from the gateway otherwise), an
optional gateway, and DNS servers. The same `/30`, `/31`, `/32` and reserved
address rules as the ethernet form apply.

Connecting creates or updates a NetworkManager profile named
`splitwire/<label>` (the SSID unless you give another label), keeps it
autoconnect-priority 50, and activates it. Passwords and private-key passwords
are passed via stdin to the helper and through `nmcli connection edit` stdin,
so they never appear in a process command line or state log.

```bash
./bin/splitwire wifi-scan
printf 'secret\n' | ./bin/splitwire wifi-apply --ssid hidden-lab --password-stdin \
  --hidden --mode static --address 10.50.0.20/24 --gateway 10.50.0.1 \
  --dns 10.50.0.53 --name hidden-lab
printf 'corp-secret\n' | ./bin/splitwire wifi-apply --ssid hidden-corp --hidden \
  --security wpa-eap --eap peap --identity alice --password-stdin \
  --ca-cert /etc/ssl/certs/corp-ca.pem --domain-suffix-match corp.example.com \
  --name hidden-corp
./bin/splitwire wifi-ip --mode static --address 192.168.1.50/24 \
  --gateway 192.168.1.254 --dns 1.1.1.1
```

## Priority scenarios

**Wi-Fi internet, cable internal, targets on the cable's subnet**

```
Split · Priority Wi-Fi · 10.10.10.5/24 · Gateway 10.10.10.1
Internal: (empty) · DNS: (optional)
```

**Cable is the uplink, Wi-Fi as fallback, internal ranges pinned**

```
Split · Priority Ethernet · 10.10.10.5/24 · Gateway 10.10.10.1
Internal: 10.20.0.0/16
```

**Client resolver for a known AD domain, Wi-Fi still default**

```
Split · Priority Wi-Fi · DNS 10.10.10.10 · Domain corp.local
```

**Client resolver answers everything**

```
Split · Priority Wi-Fi · DNS 10.10.10.10 · All lookups: on
```

## Scenarios

**Wi-Fi internet, cable internal, everything is on the cable's subnet**

```
Mode: Split · Address: 10.10.10.5/24 · Gateway: 10.10.10.1
Internal: (empty) · DNS: (optional)
```

**Wi-Fi internet, cable internal, targets are behind the gateway**

```
Mode: Split · Priority: Wi-Fi · Address: 10.10.10.5/24 · Gateway: 10.10.10.1
Internal: 10.20.0.0/16, 172.16.5.0/24
DNS: 10.10.10.10 · Domain: corp.local
```

**Cable is the internet uplink**

```
Mode: Internet · Address: 192.168.50.20/24 · Gateway: 192.168.50.1
DNS: 1.1.1.1 (or leave empty to use DHCP)
```

Or keep Split and pick **Priority: Ethernet** when you also want the Internal
routes pinned with a fixed metric.

**Direct device: iDRAC, switch, camera, another laptop**

```
Mode: Isolated · Address: 169.254.10.5/16   (or a static address the device expects)
Gateway: none · Internal: none · DNS: none
```

**Client port hands out DHCP, Wi-Fi must keep internet**

```
Mode: Automatic · Keep Wi-Fi as default: on
```

**Client port hands out DHCP and is the internet uplink**

```
Mode: Automatic · Keep Wi-Fi as default: off
```

**A /28 lab subnet**

```
Address: 10.10.20.5/28 · Gateway: 10.10.20.1
```

**Point-to-point /31**

```
Address: 10.10.30.1/31 · Gateway: 10.10.30.0
```

**A single host /32 with an off-subnet gateway**

```
Address: 10.10.40.5/32 · Gateway: 10.10.40.1
```

**Several clients, one port**

Save each setup under its own label (`lab`, `client-a`, `dhcp-lab`) and use
**PROFILES → Switch**. Only one is active at a time; the others stay saved.

## Verify

```bash
ip -br addr show enp7s0        # the address and prefix
ip route                       # connected + internal routes
ip route get 10.20.5.20        # which route a target takes
ip route get 1.1.1.1           # which link carries the internet
resolvectl status enp7s0       # DNS the link actually got, and its domains
resolvectl dns enp7s0
dig @10.10.10.10 host.corp.local
```

If `ip route get` shows Wi-Fi for an internal target, the Internal entry is
missing. If it shows the cable but nothing answers, the gateway or upstream
route is the problem. If `resolvectl dns enp7s0` is empty while DNS is set, the
server has no routing domain (add Domain or All lookups) or a global override
is active.

## Profiles and rollback

- **Apply** saves a NetworkManager profile named `splitwire/<label>`.
- The **Profile** field shows whether Apply will create a new profile or update
  the existing one.
- **PROFILES** lists saved profiles for the selected port. Click one to load it
  for editing, **Switch** to activate it as saved, or hover and use the trash
  icon (click twice) to delete it.
- **Restore previous** undoes the last Apply, including restoring settings or
  removing a profile that Apply created.
- **Disconnect** leaves the port down until you switch a profile back on.

CLI equivalents:

```bash
./bin/splitwire snapshot
./bin/splitwire apply --iface enp7s0 --mode split --priority wifi \
  --address 10.10.10.5/24 --gateway 10.10.10.1 \
  --routes 10.20.0.0/16 --dns 10.10.10.10 --dns-search corp.local --name lab
./bin/splitwire apply --iface enp7s0 --mode split --priority ethernet \
  --address 10.10.10.5/24 --gateway 10.10.10.1 --name lab-uplink
./bin/splitwire activate --name splitwire/lab
./bin/splitwire dns-handoff
./bin/splitwire wifi-scan
printf 'secret\n' | ./bin/splitwire wifi-apply --ssid hidden-lab --password-stdin --hidden
./bin/splitwire delete splitwire/lab
./bin/splitwire revert
./bin/splitwire doctor
```

## Common problems

- **“Gateway is outside the subnet”** — the prefix is too small. Change the
  prefix dropdown or correct the gateway.
- **Internal host timeouts** — add the CIDR behind the gateway to Internal, or
  the target is not routed on the client side.
- **Everything breaks after adding a route** — the route overlaps the Wi-Fi
  subnet. Use a narrower CIDR.
- **Cable unplugged** — the profile is still saved and activates when the link
  comes up.
- **DHCP never finishes** — there is no DHCP server on that port; use a static
  address or Isolated mode.
- **Two default routes** — Split with Priority Wi-Fi and Isolated never add one.
  If a target still leaves via the cable, check `ip route` for an old profile.
- **DNS saved but nothing resolves** — set **Domain**, or turn on **All
  lookups**; NetworkManager will not register a server with neither.
- **DNS panel warning about Omarchy** — `omarchy dns` is overriding every
  profile. Press **Hand DNS back to connections**, or `./bin/splitwire dns-handoff`.

# License

MIT
