use std::fs;
use std::path::Path;
use std::process::Command;

use splitwire_core::{
    scaffold_plan, ApplyReport, Capabilities, Cidr, DesiredState, DryRunPlan, LinkInfo, LinkKind,
    NetworkProvider, Snapshot,
};

pub struct LinuxProvider;

impl LinuxProvider {
    pub fn new() -> Self {
        Self
    }
}

impl Default for LinuxProvider {
    fn default() -> Self {
        Self::new()
    }
}

fn run(cmd: &[&str]) -> Option<String> {
    let program = *cmd.first()?;
    let output = Command::new(program).args(&cmd[1..]).output().ok()?;
    if !output.status.success() {
        return None;
    }
    String::from_utf8(output.stdout).ok()
}

fn ipv4_details(iface: &str) -> (Option<String>, Option<String>) {
    let Some(output) = run(&["ip", "-4", "-o", "addr", "show", "dev", iface]) else {
        return (None, None);
    };
    let Some(cidr_text) = output
        .split_whitespace()
        .skip_while(|token| *token != "inet")
        .nth(1)
    else {
        return (None, None);
    };
    let subnet = Cidr::parse(cidr_text).map(|cidr| cidr.canonical());
    (Some(cidr_text.to_string()), subnet)
}

fn gateway_for(iface: &str) -> Option<String> {
    let output = run(&["ip", "-4", "route", "show", "default", "dev", iface])?;
    for line in output.lines() {
        let tokens: Vec<&str> = line.split_whitespace().collect();
        if let Some(index) = tokens.iter().position(|token| *token == "via") {
            if let Some(value) = tokens.get(index + 1) {
                return Some((*value).to_string());
            }
        }
    }
    None
}

fn driver_for(iface: &str) -> Option<String> {
    let link = fs::read_link(
        Path::new("/sys/class/net")
            .join(iface)
            .join("device/driver"),
    )
    .ok()?;
    link.file_name()
        .map(|name| name.to_string_lossy().to_string())
}

fn metered_for(iface: &str) -> bool {
    run(&[
        "nmcli",
        "-t",
        "-f",
        "GENERAL.METERED",
        "device",
        "show",
        iface,
    ])
    .map(|value| value.to_lowercase().contains(":yes"))
    .unwrap_or(false)
}

fn dns_override_active() -> bool {
    let Ok(entries) = fs::read_dir("/etc/NetworkManager/conf.d") else {
        return false;
    };
    entries
        .flatten()
        .filter_map(|entry| fs::read_to_string(entry.path()).ok())
        .any(|text| text.contains("[global-dns-domain-*]"))
}

fn resolv_conf_servers() -> Vec<String> {
    let Ok(text) = fs::read_to_string("/etc/resolv.conf") else {
        return Vec::new();
    };
    let mut servers = Vec::new();
    for line in text.lines() {
        let mut tokens = line.split_whitespace();
        if tokens.next() != Some("nameserver") {
            continue;
        }
        if let Some(server) = tokens.next() {
            if !server.starts_with("127.") && !servers.iter().any(|item| item == server) {
                servers.push(server.to_string());
            }
        }
    }
    servers
}

impl NetworkProvider for LinuxProvider {
    fn platform(&self) -> &'static str {
        "linux"
    }

    fn provider_name(&self) -> &'static str {
        "networkmanager-scaffold"
    }

    fn capabilities(&self) -> Capabilities {
        Capabilities {
            flow_rules: true,
            enterprise_wifi: true,
            ipv6_details: true,
            dns_split: true,
            usb_tether_detection: true,
            rollback: false,
            requires_elevation: false,
            apply_supported: false,
        }
    }

    fn snapshot(&self) -> Result<Snapshot, String> {
        let mut links = Vec::new();
        let status = run(&[
            "nmcli",
            "-t",
            "-f",
            "DEVICE,TYPE,STATE,CONNECTION",
            "device",
            "status",
        ]);
        if let Some(ref output) = status {
            for line in output.lines() {
                let parts: Vec<&str> = line.splitn(4, ':').collect();
                if parts.len() < 3 {
                    continue;
                }
                let kind = match parts[1] {
                    "wifi" => LinkKind::Wifi,
                    "ethernet" => LinkKind::Ethernet,
                    _ => continue,
                };
                let iface = parts[0];
                let connected = parts[2] == "connected";
                let (ipv4, subnet) = ipv4_details(iface);
                let gateway = gateway_for(iface);
                let driver = driver_for(iface);
                let usb_tether = matches!(driver.as_deref(), Some("rndis_host" | "rndis_wlan"));
                links.push(LinkInfo {
                    kind,
                    label: kind.label().to_string(),
                    interface: iface.to_string(),
                    ipv4,
                    subnet,
                    gateway,
                    connected,
                    metered: metered_for(iface) || usb_tether,
                    usb_tether,
                });
            }
        }

        let mut default_link = None;
        if let Some(output) = run(&["ip", "-4", "route", "show", "default"]) {
            let mut best: Option<(u32, String)> = None;
            for line in output.lines() {
                let tokens: Vec<&str> = line.split_whitespace().collect();
                let dev = tokens
                    .iter()
                    .position(|token| *token == "dev")
                    .and_then(|index| tokens.get(index + 1))
                    .map(|value| (*value).to_string());
                let metric = tokens
                    .iter()
                    .position(|token| *token == "metric")
                    .and_then(|index| tokens.get(index + 1))
                    .and_then(|value| value.parse::<u32>().ok())
                    .unwrap_or(0);
                if let Some(dev) = dev {
                    if best
                        .as_ref()
                        .map(|(current, _)| metric < *current)
                        .unwrap_or(true)
                    {
                        best = Some((metric, dev));
                    }
                }
            }
            if let Some((_, dev)) = best {
                default_link = links
                    .iter()
                    .find(|link| link.interface == dev)
                    .map(|link| link.kind);
            }
        }
        if default_link.is_none() {
            default_link = links
                .iter()
                .find(|link| link.connected)
                .or_else(|| links.first())
                .map(|link| link.kind);
        }

        let scaffold_note = if status.is_none() {
            "Linux NetworkManager was not found. This scaffold can still preview rules, but apply/rollback providers are not implemented yet.".to_string()
        } else {
            "Linux NetworkManager provider is read-only in this scaffold. Dry-run planning works; apply, rollback, and live route changes are the next milestone.".to_string()
        };

        Ok(Snapshot {
            platform: self.platform().to_string(),
            provider: self.provider_name().to_string(),
            capabilities: self.capabilities(),
            links,
            default_link,
            dns_servers: resolv_conf_servers(),
            dns_override: dns_override_active(),
            read_only: true,
            scaffold_note,
        })
    }

    fn dry_run_plan(&self, desired: &DesiredState) -> Result<DryRunPlan, String> {
        let mut commands = vec![
            "nmcli connection show --active  # snapshot active connections".to_string(),
            format!(
                "# default path: {} (lower metric / owns 0.0.0.0/0)",
                desired.default_link.label()
            ),
        ];
        for rule in desired.rules.iter().filter(|rule| rule.enabled) {
            let destination = Cidr::parse(&rule.destination)
                .map(|cidr| cidr.canonical())
                .unwrap_or_else(|| rule.destination.clone());
            let gateway = match rule.gateway.trim() {
                "direct" => "".to_string(),
                "auto" => " <link-gateway>".to_string(),
                other => format!(" {other}"),
            };
            commands.push(format!(
                "nmcli connection modify splitwire/flow-{} +ipv4.routes \"{}{}\"",
                rule.link.as_str(),
                destination,
                gateway
            ));
        }
        Ok(scaffold_plan(
            desired,
            self.platform(),
            self.provider_name(),
            commands,
            "Dry-run preview only. The Linux NetworkManager apply/rollback provider is scaffolded here and will be implemented in the Linux MVP milestone.",
        ))
    }

    fn apply(&self, _desired: &DesiredState) -> Result<ApplyReport, String> {
        Err(
            "Linux provider apply is not implemented in the architecture scaffold yet. Use the Omarchy Splitwire plugin for live Linux apply/revert, or implement the Linux MVP provider next."
                .to_string(),
        )
    }

    fn rollback(&self) -> Result<ApplyReport, String> {
        Err(
            "Linux provider rollback is not implemented in the architecture scaffold yet."
                .to_string(),
        )
    }
}
