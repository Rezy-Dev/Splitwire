# Description

Splitwire is an Omarchy bar plugin for dual-network field work. Wi-Fi keeps the
internet while the ethernet cable carries internal routes, or the cable takes
over as the default route, or it runs isolated with no gateway at all. Static
and DHCP addressing, DNS, automatic subnet detection, live validation and a
one-click rollback are stored as NetworkManager profiles, so the setup survives
a replug and a reboot. Saved profiles switch with one click and can be deleted
without leaving the panel.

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

## The four modes

| Mode | Address | Default route | Use it for |
|---|---|---|---|
| **Split** | static | Wi-Fi keeps it | Wi-Fi internet + cable for internal networks |
| **Internet** | static | cable takes it | the cable is the uplink |
| **Isolated** | static, no gateway | none | one device, a switch, an appliance |
| **Automatic** | DHCP | optional | the network hands out a lease |

**Split** is the field-work mode. The cable gets an address and, if needed, a
gateway for its own routes, but it never installs a `0.0.0.0/0` default route.
Wi-Fi stays the default, so browsing, package updates and VPN keep working.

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

Optional. The server(s) go on the cable's profile; comma-separate several.

In Split mode the cable has no default route, so `systemd-resolved` will not
send ordinary lookups to that server. It is still used when the cable owns the
default route (Internet mode), and you can always query it directly:

```bash
dig @10.10.10.10 host.corp.local
```

There is no search-domain field in the panel. If you need one for a particular
engagement, the CLI accepts it:

```bash
./bin/splitwire apply --iface enp7s0 --mode split \
  --address 10.10.10.5/24 --gateway 10.10.10.1 \
  --dns 10.10.10.10 --dns-search corp.local --name lab
```

## Scenarios

**Wi-Fi internet, cable internal, everything is on the cable's subnet**

```
Mode: Split · Address: 10.10.10.5/24 · Gateway: 10.10.10.1
Internal: (empty) · DNS: (optional)
```

**Wi-Fi internet, cable internal, targets are behind the gateway**

```
Mode: Split · Address: 10.10.10.5/24 · Gateway: 10.10.10.1
Internal: 10.20.0.0/16, 172.16.5.0/24
DNS: 10.10.10.10
```

**Cable is the internet uplink**

```
Mode: Internet · Address: 192.168.50.20/24 · Gateway: 192.168.50.1
DNS: 1.1.1.1 (or leave empty to use DHCP)
```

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
resolvectl status enp7s0       # DNS the link actually got
dig @10.10.10.10 host.corp.local
```

If `ip route get` shows Wi-Fi for an internal target, the Internal entry is
missing. If it shows the cable but nothing answers, the gateway or upstream
route is the problem.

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
./bin/splitwire apply --iface enp7s0 --mode split \
  --address 10.10.10.5/24 --gateway 10.10.10.1 \
  --routes 10.20.0.0/16 --dns 10.10.10.10 --name lab
./bin/splitwire activate --name splitwire/lab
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
- **Two default routes** — Split and Isolated never add one. If a target still
  leaves via the cable, check `ip route` for an old profile.

# License

MIT
