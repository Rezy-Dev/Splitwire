mod platform;

use std::sync::Arc;

use serde::Deserialize;
use splitwire_core::{
    evaluate_target, validate_configuration, DesiredState, FlowRule, LinkInfo, LinkKind,
    NetworkProvider, RoutePreview, ValidationReport,
};
use tauri::State;

struct AppState {
    provider: Arc<dyn NetworkProvider>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PreviewRequest {
    target: String,
    default_link: LinkKind,
    rules: Vec<FlowRule>,
    links: Vec<LinkInfo>,
}

#[tauri::command]
fn get_snapshot(state: State<'_, AppState>) -> Result<splitwire_core::Snapshot, String> {
    state.provider.snapshot()
}

#[tauri::command]
fn validate_plan(desired: DesiredState) -> ValidationReport {
    validate_configuration(desired.default_link, &desired.rules, &desired.links)
}

#[tauri::command]
fn preview_target(request: PreviewRequest) -> Result<RoutePreview, String> {
    evaluate_target(
        &request.target,
        request.default_link,
        &request.rules,
        &request.links,
    )
}

#[tauri::command]
fn dry_run_plan(
    state: State<'_, AppState>,
    desired: DesiredState,
) -> Result<splitwire_core::DryRunPlan, String> {
    let report = validate_configuration(desired.default_link, &desired.rules, &desired.links);
    if !report.ok {
        return Err(report.errors.join("\n"));
    }
    state.provider.dry_run_plan(&desired)
}

#[tauri::command]
fn apply_plan(
    state: State<'_, AppState>,
    desired: DesiredState,
) -> Result<splitwire_core::ApplyReport, String> {
    let report = validate_configuration(desired.default_link, &desired.rules, &desired.links);
    if !report.ok {
        return Err(report.errors.join("\n"));
    }
    state.provider.apply(&desired)
}

#[tauri::command]
fn rollback(state: State<'_, AppState>) -> Result<splitwire_core::ApplyReport, String> {
    state.provider.rollback()
}

pub fn run() {
    let provider = platform::current_provider();
    tauri::Builder::default()
        .manage(AppState { provider })
        .invoke_handler(tauri::generate_handler![
            get_snapshot,
            validate_plan,
            preview_target,
            dry_run_plan,
            apply_plan,
            rollback
        ])
        .run(tauri::generate_context!())
        .expect("error while running Splitwire Desktop");
}
