use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LinkKind {
    Wifi,
    Ethernet,
}

impl LinkKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Wifi => "wifi",
            Self::Ethernet => "ethernet",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Wifi => "Wi-Fi",
            Self::Ethernet => "Ethernet",
        }
    }

    pub fn other(self) -> Self {
        match self {
            Self::Wifi => Self::Ethernet,
            Self::Ethernet => Self::Wifi,
        }
    }
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FlowRule {
    pub destination: String,
    pub link: LinkKind,
    /// `direct`, `auto`, or an explicit IPv4 next hop.
    pub gateway: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LinkInfo {
    pub kind: LinkKind,
    pub label: String,
    pub interface: String,
    pub ipv4: Option<String>,
    pub subnet: Option<String>,
    pub gateway: Option<String>,
    #[serde(default)]
    pub connected: bool,
    #[serde(default)]
    pub metered: bool,
    #[serde(default)]
    pub usb_tether: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Capabilities {
    pub flow_rules: bool,
    pub enterprise_wifi: bool,
    pub ipv6_details: bool,
    pub dns_split: bool,
    pub usb_tether_detection: bool,
    pub rollback: bool,
    pub requires_elevation: bool,
    pub apply_supported: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub platform: String,
    pub provider: String,
    pub capabilities: Capabilities,
    pub links: Vec<LinkInfo>,
    pub default_link: Option<LinkKind>,
    pub dns_servers: Vec<String>,
    pub dns_override: bool,
    pub read_only: bool,
    pub scaffold_note: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesiredState {
    pub default_link: LinkKind,
    pub rules: Vec<FlowRule>,
    pub links: Vec<LinkInfo>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanStep {
    pub title: String,
    pub detail: String,
    pub kind: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DryRunPlan {
    pub platform: String,
    pub provider: String,
    pub safe: bool,
    pub steps: Vec<PlanStep>,
    pub commands: Vec<String>,
    pub note: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ApplyReport {
    pub ok: bool,
    pub applied: bool,
    pub message: String,
    pub steps: Vec<PlanStep>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ValidationReport {
    pub ok: bool,
    pub errors: Vec<String>,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoutePreview {
    pub target: String,
    pub link: LinkKind,
    pub iface: String,
    pub gateway: Option<String>,
    pub source: Option<String>,
    pub matched: String,
    pub matched_destination: String,
    pub default_route: bool,
    pub via: String,
}
