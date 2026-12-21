use crate::model::{Capabilities, DesiredState, DryRunPlan, PlanStep, Snapshot};
use crate::routing::Cidr;

pub trait NetworkProvider: Send + Sync {
    fn platform(&self) -> &'static str;
    fn provider_name(&self) -> &'static str;
    fn capabilities(&self) -> Capabilities;
    fn snapshot(&self) -> Result<Snapshot, String>;
    fn dry_run_plan(&self, desired: &DesiredState) -> Result<DryRunPlan, String>;
    fn apply(&self, desired: &DesiredState) -> Result<crate::model::ApplyReport, String>;
    fn rollback(&self) -> Result<crate::model::ApplyReport, String>;
}

pub fn base_steps(desired: &DesiredState) -> Vec<PlanStep> {
    let mut steps = vec![PlanStep {
        title: "Snapshot current routing".to_string(),
        detail: "Save a provider rollback point before changing profiles or routes.".to_string(),
        kind: "snapshot".to_string(),
    }];
    let default_label = desired.default_link.label();
    let other_label = desired.default_link.other().label();
    steps.push(PlanStep {
        title: format!("Set default path to {default_label}"),
        detail: format!(
            "{default_label} owns 0.0.0.0/0; {other_label} must not claim the default route."
        ),
        kind: "default-path".to_string(),
    });
    for rule in desired.rules.iter().filter(|rule| rule.enabled) {
        let destination = Cidr::parse(&rule.destination)
            .map(|cidr| cidr.canonical())
            .unwrap_or_else(|| rule.destination.clone());
        let gateway = match rule.gateway.trim() {
            "direct" => "on-link (direct)".to_string(),
            "auto" => "link gateway (auto)".to_string(),
            other => format!("via {other}"),
        };
        steps.push(PlanStep {
            title: format!("Route {destination} via {}", rule.link.label()),
            detail: gateway,
            kind: "flow-rule".to_string(),
        });
    }
    steps.push(PlanStep {
        title: "Verify effective routes".to_string(),
        detail: format!(
            "Check default routing and each enabled rule with the provider after apply (default: {default_label})."
        ),
        kind: "verify".to_string(),
    });
    steps
}

pub fn scaffold_plan(
    desired: &DesiredState,
    platform: &str,
    provider: &str,
    commands: Vec<String>,
    note: impl Into<String>,
) -> DryRunPlan {
    DryRunPlan {
        platform: platform.to_string(),
        provider: provider.to_string(),
        safe: true,
        steps: base_steps(desired),
        commands,
        note: note.into(),
    }
}
