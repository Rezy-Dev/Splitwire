use std::collections::HashSet;
use std::net::Ipv4Addr;

use crate::model::{FlowRule, LinkInfo, LinkKind, RoutePreview, ValidationReport};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Cidr {
    pub network: u32,
    pub prefix: u8,
    pub ip: Ipv4Addr,
}

impl Cidr {
    pub fn parse(text: &str) -> Option<Self> {
        let raw = text.trim();
        if raw.is_empty() {
            return None;
        }
        let mut parts = raw.split('/');
        let address = parts.next()?;
        let prefix_text = parts.next();
        if parts.next().is_some() {
            return None;
        }
        let ip: Ipv4Addr = address.parse().ok()?;
        let prefix = match prefix_text {
            Some(value) => value.parse::<u8>().ok()?,
            None => 32,
        };
        if prefix > 32 {
            return None;
        }
        let mask = if prefix == 0 {
            0
        } else {
            u32::MAX << (32 - prefix)
        };
        Some(Self {
            network: u32::from(ip) & mask,
            prefix,
            ip,
        })
    }

    pub fn mask(&self) -> u32 {
        if self.prefix == 0 {
            0
        } else {
            u32::MAX << (32 - self.prefix)
        }
    }

    pub fn within(&self, other: &Self) -> bool {
        self.network & other.mask() == other.network
    }

    pub fn overlaps(&self, other: &Self) -> bool {
        self.within(other) || other.within(self)
    }

    pub fn canonical(&self) -> String {
        format!("{}/{}", Ipv4Addr::from(self.network), self.prefix)
    }
}

impl std::fmt::Display for Cidr {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.canonical())
    }
}

pub fn validate_configuration(
    default_link: LinkKind,
    rules: &[FlowRule],
    links: &[LinkInfo],
) -> ValidationReport {
    let mut errors = Vec::new();
    let mut warnings = Vec::new();
    let mut seen = HashSet::new();

    if !links.iter().any(|link| link.kind == default_link) {
        warnings.push(format!(
            "Default path {} is not currently present in the topology.",
            default_link.label()
        ));
    }

    for rule in rules {
        let Some(cidr) = Cidr::parse(&rule.destination) else {
            errors.push(format!("Invalid rule destination: {}", rule.destination));
            continue;
        };
        let canonical = cidr.canonical();
        if cidr.prefix == 0 {
            errors.push("0.0.0.0/0 must be set as Default Path, not a flow rule.".to_string());
            continue;
        }
        if !seen.insert(canonical.clone()) {
            warnings.push(format!(
                "Duplicate prefix {canonical} — only one route per prefix can win."
            ));
        }
        let gateway = rule.gateway.trim();
        if gateway != "direct" && gateway != "auto" && gateway.parse::<Ipv4Addr>().is_err() {
            errors.push(format!(
                "Rule {canonical} has invalid gateway {}.",
                rule.gateway
            ));
        }
        if let Some(other) = links.iter().find(|link| link.kind == rule.link.other()) {
            if let Some(other_subnet) = other.subnet.as_deref().and_then(Cidr::parse) {
                if cidr.overlaps(&other_subnet) {
                    warnings.push(format!(
                        "{canonical} overlaps {}'s subnet {}; lower metric / longest prefix decides that range.",
                        other.label,
                        other_subnet.canonical()
                    ));
                }
            }
        }
        if gateway == "direct" {
            let link = links.iter().find(|link| link.kind == rule.link);
            let on_link = link
                .and_then(|item| item.subnet.as_deref())
                .and_then(Cidr::parse)
                .map(|subnet| cidr.prefix >= subnet.prefix && cidr.within(&subnet))
                .unwrap_or(false);
            if let Some(link) = link {
                if let Some(subnet) = &link.subnet {
                    if !on_link {
                        warnings.push(format!(
                            "{canonical} is not on-link for {} {subnet}; use a gateway instead of direct.",
                            link.label
                        ));
                    }
                }
            }
        }
    }

    ValidationReport {
        ok: errors.is_empty(),
        errors,
        warnings,
    }
}

pub fn evaluate_target(
    target: &str,
    default_link: LinkKind,
    rules: &[FlowRule],
    links: &[LinkInfo],
) -> Result<RoutePreview, String> {
    let target_ip: Ipv4Addr = target
        .trim()
        .parse()
        .map_err(|_| "Enter a valid IPv4 address.".to_string())?;
    let target_u32 = u32::from(target_ip);

    let mut best: Option<(&FlowRule, Cidr)> = None;
    for rule in rules.iter().filter(|rule| rule.enabled) {
        let Some(cidr) = Cidr::parse(&rule.destination) else {
            continue;
        };
        if cidr.prefix == 0 || (target_u32 & cidr.mask()) != cidr.network {
            continue;
        }
        if best
            .map(|(_, current)| cidr.prefix > current.prefix)
            .unwrap_or(true)
        {
            best = Some((rule, cidr));
        }
    }

    let (link_kind, gateway, matched, matched_destination, default_route) = match best {
        Some((rule, cidr)) => {
            let gateway = match rule.gateway.trim() {
                "direct" => None,
                "auto" => links
                    .iter()
                    .find(|link| link.kind == rule.link)
                    .and_then(|link| link.gateway.clone()),
                other => Some(other.to_string()),
            };
            (
                rule.link,
                gateway,
                format!("rule {cidr}"),
                cidr.canonical(),
                false,
            )
        }
        None => {
            let link = links.iter().find(|link| link.kind == default_link);
            (
                default_link,
                link.and_then(|item| item.gateway.clone()),
                "default route".to_string(),
                "default".to_string(),
                true,
            )
        }
    };

    let link = links
        .iter()
        .find(|item| item.kind == link_kind)
        .ok_or_else(|| format!("Interface not available: {}", link_kind.as_str()))?;
    let via = if best.is_some() && gateway.is_none() {
        "on-link".to_string()
    } else {
        format!(
            "via {}",
            gateway.clone().unwrap_or_else(|| "gateway".to_string())
        )
    };
    let source = link
        .ipv4
        .as_deref()
        .and_then(|value| value.split('/').next())
        .map(str::to_string);

    Ok(RoutePreview {
        target: target_ip.to_string(),
        link: link_kind,
        iface: link.interface.clone(),
        gateway,
        source,
        matched,
        matched_destination,
        default_route,
        via,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn link(kind: LinkKind, iface: &str, ipv4: &str, subnet: &str, gateway: &str) -> LinkInfo {
        LinkInfo {
            kind,
            label: kind.label().to_string(),
            interface: iface.to_string(),
            ipv4: Some(ipv4.to_string()),
            subnet: Some(subnet.to_string()),
            gateway: Some(gateway.to_string()),
            connected: true,
            metered: false,
            usb_tether: false,
        }
    }

    fn topology() -> Vec<LinkInfo> {
        vec![
            link(
                LinkKind::Wifi,
                "wlan0",
                "192.168.1.20/24",
                "192.168.1.0/24",
                "192.168.1.254",
            ),
            link(
                LinkKind::Ethernet,
                "eth0",
                "10.10.0.5/24",
                "10.10.0.0/24",
                "10.10.0.1",
            ),
        ]
    }

    fn rule(destination: &str, link: LinkKind, gateway: &str) -> FlowRule {
        FlowRule {
            destination: destination.to_string(),
            link,
            gateway: gateway.to_string(),
            enabled: true,
        }
    }

    #[test]
    fn parses_and_canonicalizes_cidr() {
        assert_eq!(
            Cidr::parse("10.20.5.9/16").unwrap().canonical(),
            "10.20.0.0/16"
        );
        assert_eq!(
            Cidr::parse("203.0.113.10").unwrap().canonical(),
            "203.0.113.10/32"
        );
        assert!(Cidr::parse("10.20.0.0/33").is_none());
        assert!(Cidr::parse("not-an-ip/24").is_none());
    }

    #[test]
    fn longest_prefix_wins_and_disabled_rules_are_ignored() {
        let links = topology();
        let rules = vec![
            rule("10.0.0.0/8", LinkKind::Wifi, "auto"),
            rule("10.20.0.0/16", LinkKind::Ethernet, "10.10.0.1"),
            FlowRule {
                enabled: false,
                ..rule("10.20.5.0/24", LinkKind::Wifi, "auto")
            },
        ];
        let preview = evaluate_target("10.20.5.9", LinkKind::Wifi, &rules, &links).unwrap();
        assert_eq!(preview.link, LinkKind::Ethernet);
        assert_eq!(preview.matched_destination, "10.20.0.0/16");
        assert_eq!(preview.gateway.as_deref(), Some("10.10.0.1"));
    }

    #[test]
    fn falls_back_to_default_path() {
        let links = topology();
        let rules = vec![rule("10.20.0.0/16", LinkKind::Ethernet, "10.10.0.1")];
        let preview = evaluate_target("1.1.1.1", LinkKind::Wifi, &rules, &links).unwrap();
        assert_eq!(preview.link, LinkKind::Wifi);
        assert!(preview.default_route);
        assert_eq!(preview.gateway.as_deref(), Some("192.168.1.254"));
    }

    #[test]
    fn rejects_invalid_target() {
        let links = topology();
        assert!(evaluate_target("999.1.1.1", LinkKind::Wifi, &[], &links).is_err());
    }

    #[test]
    fn direct_rule_previews_on_link() {
        let links = topology();
        let rules = vec![rule("10.10.0.0/24", LinkKind::Ethernet, "direct")];
        let preview = evaluate_target("10.10.0.50", LinkKind::Wifi, &rules, &links).unwrap();
        assert_eq!(preview.via, "on-link");
        assert_eq!(preview.source.as_deref(), Some("10.10.0.5"));
    }

    #[test]
    fn validation_reports_duplicate_overlap_and_direct_errors() {
        let links = topology();
        let rules = vec![
            rule("192.168.1.0/24", LinkKind::Ethernet, "direct"),
            rule("192.168.1.0/24", LinkKind::Ethernet, "direct"),
        ];
        let report = validate_configuration(LinkKind::Wifi, &rules, &links);
        assert!(report
            .warnings
            .iter()
            .any(|item| item.contains("Duplicate prefix")));
        assert!(report.warnings.iter().any(|item| item.contains("overlaps")));
        assert!(report
            .warnings
            .iter()
            .any(|item| item.contains("not on-link")));

        let invalid = vec![
            rule("0.0.0.0/0", LinkKind::Ethernet, "direct"),
            rule("bad-cidr", LinkKind::Ethernet, "direct"),
            rule("10.20.0.0/16", LinkKind::Ethernet, "not-a-gateway"),
        ];
        let report = validate_configuration(LinkKind::Wifi, &invalid, &links);
        assert!(!report.ok);
        assert_eq!(report.errors.len(), 3);
    }

    #[test]
    fn missing_default_link_warns() {
        let report = validate_configuration(LinkKind::Wifi, &[], &[]);
        assert!(report.ok);
        assert!(report
            .warnings
            .iter()
            .any(|item| item.contains("not currently present")));
    }
}
