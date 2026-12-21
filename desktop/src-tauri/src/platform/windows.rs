use splitwire_core::{
    scaffold_plan, ApplyReport, Capabilities, DesiredState, DryRunPlan, NetworkProvider, Snapshot,
};

pub struct WindowsProvider;

impl WindowsProvider {
    pub fn new() -> Self {
        Self
    }
}

impl Default for WindowsProvider {
    fn default() -> Self {
        Self::new()
    }
}

impl NetworkProvider for WindowsProvider {
    fn platform(&self) -> &'static str {
        "windows"
    }

    fn provider_name(&self) -> &'static str {
        "windows-scaffold"
    }

    fn capabilities(&self) -> Capabilities {
        Capabilities {
            flow_rules: true,
            enterprise_wifi: true,
            ipv6_details: true,
            dns_split: true,
            usb_tether_detection: true,
            rollback: false,
            requires_elevation: true,
            apply_supported: false,
        }
    }

    fn snapshot(&self) -> Result<Snapshot, String> {
        Ok(Snapshot {
            platform: self.platform().to_string(),
            provider: self.provider_name().to_string(),
            capabilities: self.capabilities(),
            links: Vec::new(),
            default_link: None,
            dns_servers: Vec::new(),
            dns_override: false,
            read_only: true,
            scaffold_note: "Windows provider scaffold. Planned backend: PowerShell/New-NetRoute persistent routes and metrics, WLAN API XML profiles, DNS client/NRPT, and an elevated helper for apply/rollback.".to_string(),
        })
    }

    fn dry_run_plan(&self, desired: &DesiredState) -> Result<DryRunPlan, String> {
        let commands = desired
            .rules
            .iter()
            .filter(|rule| rule.enabled)
            .map(|rule| {
                format!(
                    "New-NetRoute -DestinationPrefix {} -InterfaceAlias <{}> -NextHop {} -PolicyStore PersistentStore",
                    rule.destination,
                    rule.link.label(),
                    if rule.gateway == "direct" { "0.0.0.0" } else { &rule.gateway }
                )
            })
            .collect();
        Ok(scaffold_plan(
            desired,
            self.platform(),
            self.provider_name(),
            commands,
            "Windows dry-run preview only. Live changes require the elevated Windows helper/provider milestone.",
        ))
    }

    fn apply(&self, _desired: &DesiredState) -> Result<ApplyReport, String> {
        Err(
            "Windows provider apply is not implemented yet. The scaffold defines the provider contract and elevated-helper boundary."
                .to_string(),
        )
    }

    fn rollback(&self) -> Result<ApplyReport, String> {
        Err("Windows provider rollback is not implemented yet.".to_string())
    }
}
