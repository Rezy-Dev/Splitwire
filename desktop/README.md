# Splitwire Desktop (Cross-platform scaffold)

A Tauri v2 + Rust scaffold for a Windows / macOS / Linux network control app.
It lives in `desktop/` alongside the Omarchy QML plugin in the parent directory;
the plugin remains the live Linux/NetworkManager implementation while this app
establishes the shared core, provider contracts, UI shell and tray.

## Scope

Splitwire Desktop focuses on **controlling traffic flow across two networks**:
link selection, default path, destination flow rules, validation, preview and
rollback. Wi-Fi connection management — including joining hidden SSIDs and
credential entry — is intentionally out of scope; use the operating system or
the Omarchy plugin for Wi-Fi onboarding.

## Current status

This directory is an **architecture scaffold**:

- Shared Rust core: cross-platform link/rule model, IPv4/CIDR parsing,
  longest-prefix route preview, validation, default-path/rule planning.
- Provider contract for Linux, Windows and macOS.
- Tauri v2 desktop shell with tray icon configuration and a responsive web UI.
- Linux provider scaffold: read-only NetworkManager link snapshot (`nmcli`/`ip`
  + sysfs) and dry-run plan preview.
- Windows and macOS provider scaffolds: capabilities, provider boundary notes
  and dry-run preview shape; live discovery/apply/rollback come next.
- Apply and rollback are intentionally disabled in the scaffold until each
  platform provider has an elevated/privilege-safe implementation.

## Workspace layout

```text
crates/core/          Platform-neutral Rust core + unit tests
  src/model.rs        Links, flow rules, capabilities, snapshot, plan types
  src/routing.rs      CIDR parsing, validation, longest-prefix preview
  src/provider.rs     NetworkProvider trait + shared plan step builder
src-tauri/            Tauri v2 desktop shell (Windows/macOS/Linux)
  src/lib.rs          IPC commands (snapshot, validate, preview, dry-run)
  src/platform/       Linux, Windows, macOS provider modules
  tauri.conf.json     Window, tray icon, bundle metadata
ui/                   Static UI shell (no bundler required)
```

## Build and test

```bash
cargo test -p splitwire-core
cargo check -p splitwire-desktop
```

Run the desktop shell (requires Tauri CLI or `cargo run`):

```bash
cargo run -p splitwire-desktop
```

The UI shell can also be opened directly in a browser for layout preview; it
falls back to a static demo topology when Tauri IPC is unavailable.

## Platform provider roadmap

| Capability | Linux (NetworkManager) | Windows | macOS |
|---|---|---|---|
| Link discovery | Scaffold read-only | Planned (WLAN API / Get-NetAdapter) | Planned (CoreWLAN / networksetup) |
| Destination route rules | Planned (`nmcli` profiles) | Planned (`New-NetRoute` persistent) | Planned (`networksetup` additional routes) |
| Default path / metrics | Planned | Planned | Planned (service order / metrics) |
| Split DNS | Planned (NM/resolved) | Planned (NRPT) | Planned (`/etc/resolver`) |
| Hidden SSID management | Out of scope (use OS/Omarchy) | Out of scope | Out of scope |
| Enterprise Wi-Fi capability flag | Scaffold capability | Planned (WLAN XML profiles) | Planned (CoreWLAN / Keychain) |
| USB tether detection | Scaffold snapshot (`rndis_host`) | Planned RNDIS adapter detection | Planned USB Ethernet detection |
| Rollback | Planned | App-managed snapshots | App-managed snapshots + helper |
| Elevation | NetworkManager/polkit | Elevated helper/UAC | Privileged LaunchDaemon helper |

## Security model

- Least privilege: Linux uses NetworkManager/polkit; Windows/macOS use a
  narrow elevated helper instead of running the UI as root/admin.
- Local-only IPC: no network listeners; commands validate input in the core.
- Secrets: provider implementations must use stdin/OS secret stores and never
  place Wi-Fi passwords in command-line arguments or logs.
- Rollback: every apply snapshots provider state first and fails closed.

## Next milestone

1. Linux NetworkManager provider: live discovery + apply/rollback, preserving
   the tested scenarios from the Omarchy Splitwire plugin.
2. Windows provider: elevated helper, WLAN API, persistent routes, DNS/NRPT.
3. macOS provider: privileged helper, networksetup/CoreWLAN, split DNS.
4. Packaging/signing: deb/rpm/AUR, MSI/NSIS, DMG/pkg + notarization.
