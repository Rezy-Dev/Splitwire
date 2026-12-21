use splitwire_core::{
    scaffold_plan, ApplyReport, Capabilities, DesiredState, DryRunPlan, NetworkProvider, Snapshot,
};

pub struct MacOsProvider;

impl MacOsProvider {
    pub fn new() -> Self {
        Self
    }
}

impl Default for MacOsProvider {
    fn default() -> Self {
        Self::new()
    }
}

impl NetworkProvider for MacOsProvider {
    fn platform(&self) -> &'static str {
        "macos"
    }

    fn provider_name(&self) -> &'static str {
        "macos-scaffold"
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
            scaffold_note: "macOS provider scaffold. Planned backend: networksetup/scutil routes and service order, CoreWLAN profiles, /etc/resolver split DNS, and a privileged LaunchDaemon helper for apply/rollback.".to_string(),
        })
    }

    fn dry_run_plan(&self, desired: &DesiredState) -> Result<DryRunPlan, String> {
        let commands = desired
            .rules
            .iter()
            .filter(|rule| rule.enabled)
            .map(|rule| {
                format!(
                    "networksetup -setadditionalroutes <{}> {} 255.255.255.0 {}",
                    rule.link.label(),
                    rule.destination,
                    if rule.gateway == "direct" {
                        "<on-link>"
                    } else {
                        &rule.gateway
                    }
                )
            })
            .collect();
        Ok(scaffold_plan(
            desired,
            self.platform(),
            self.provider_name(),
            commands,
            "macOS dry-run preview only. Persistent changes require the privileged helper/provider milestone.",
        ))
    }

    fn apply(&self, _desired: &DesiredState) -> Result<ApplyReport, String> {
        Err(
            "macOS provider apply is not implemented yet. The scaffold defines the provider contract and privileged-helper boundary."
                .to_string(),
        )
    }

    fn rollback(&self) -> Result<ApplyReport, String> {
        Err("macOS provider rollback is not implemented yet.".to_string())
    }
}
