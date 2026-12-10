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

# License

MIT
