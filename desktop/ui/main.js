const state = {
  snapshot: null,
  links: [],
  defaultLink: "wifi",
  rules: [
    { destination: "10.10.0.0/24", link: "ethernet", gateway: "direct", enabled: true },
    { destination: "10.20.0.0/16", link: "ethernet", gateway: "10.10.0.1", enabled: true },
    { destination: "203.0.113.10/32", link: "wifi", gateway: "auto", enabled: true },
  ],
  lastPreview: null,
  lastPlan: null,
};

const $ = (selector) => document.querySelector(selector);

async function invoke(command, args = {}) {
  if (window.__TAURI__?.core?.invoke) {
    return window.__TAURI__.core.invoke(command, args);
  }
  return fallbackInvoke(command, args);
}

// Browser-only demo fallback so the UI shell can be previewed without Tauri.
function parseIp(text) {
  const parts = String(text || "").trim().split(".");
  if (parts.length !== 4) return null;
  let value = 0;
  for (const part of parts) {
    if (!/^\d{1,3}$/.test(part)) return null;
    const octet = Number(part);
    if (octet > 255) return null;
    value = value * 256 + octet;
  }
  return value >>> 0;
}

function parseCidr(text) {
  const raw = String(text || "").trim();
  if (!raw) return null;
  const parts = raw.split("/");
  if (parts.length > 2) return null;
  const ip = parseIp(parts[0]);
  if (ip === null) return null;
  const prefix = parts.length > 1 ? Number(parts[1]) : 32;
  if (!Number.isInteger(prefix) || prefix < 0 || prefix > 32) return null;
  const mask = prefix === 0 ? 0 : (0xffffffff << (32 - prefix)) >>> 0;
  const network = (ip & mask) >>> 0;
  const octets = [24, 16, 8, 0].map((shift) => (network >>> shift) & 255);
  return { prefix, mask, network, canonical: `${octets.join(".")}/${prefix}` };
}

function fallbackSnapshot() {
  return {
    platform: "browser",
    provider: "static-demo",
    capabilities: {
      flowRules: true, enterpriseWifi: true, ipv6Details: true,
      dnsSplit: true, usbTetherDetection: true, rollback: false,
      requiresElevation: false, applySupported: false,
    },
    links: [
      { kind: "wifi", label: "Wi-Fi", interface: "wlp1s0", ipv4: "192.168.1.153/24", subnet: "192.168.1.0/24", gateway: "192.168.1.254", connected: true, metered: false, usbTether: false },
      { kind: "ethernet", label: "Ethernet", interface: "enp3s0f3u2", ipv4: "10.10.0.5/24", subnet: "10.10.0.0/24", gateway: "10.10.0.1", connected: true, metered: true, usbTether: true },
    ],
    defaultLink: "wifi",
    dnsServers: ["1.1.1.1", "1.0.0.1"],
    dnsOverride: false,
    readOnly: true,
    scaffoldNote: "Browser demo fallback. Launch with Tauri to use the native Linux/Windows/macOS provider scaffold.",
  };
}

function fallbackValidate(desired) {
  const errors = [];
  const warnings = [];
  const seen = new Set();
  for (const rule of desired.rules) {
    const cidr = parseCidr(rule.destination);
    if (!cidr) { errors.push(`Invalid rule destination: ${rule.destination}`); continue; }
    if (cidr.prefix === 0) { errors.push("0.0.0.0/0 must be set as Default Path, not a flow rule."); continue; }
    if (seen.has(cidr.canonical)) warnings.push(`Duplicate prefix ${cidr.canonical} — only one route per prefix can win.`);
    seen.add(cidr.canonical);
    if (rule.gateway !== "direct" && rule.gateway !== "auto" && parseIp(rule.gateway) === null) {
      errors.push(`Rule ${cidr.canonical} has invalid gateway ${rule.gateway}.`);
    }
    const otherKind = rule.link === "wifi" ? "ethernet" : "wifi";
    const other = desired.links.find((link) => link.kind === otherKind);
    const otherSubnet = other && other.subnet ? parseCidr(other.subnet) : null;
    if (otherSubnet && cidr.prefix >= otherSubnet.prefix && (cidr.network & otherSubnet.mask) >>> 0 === otherSubnet.network) {
      warnings.push(`${cidr.canonical} overlaps ${other.label}'s subnet ${other.subnet}; lower metric / longest prefix decides that range.`);
    }
    if (rule.gateway === "direct") {
      const link = desired.links.find((item) => item.kind === rule.link);
      const subnet = link && link.subnet ? parseCidr(link.subnet) : null;
      if (link && subnet && !(cidr.prefix >= subnet.prefix && (cidr.network & subnet.mask) >>> 0 === subnet.network)) {
        warnings.push(`${cidr.canonical} is not on-link for ${link.label} ${link.subnet}; use a gateway instead of direct.`);
      }
    }
  }
  return { ok: errors.length === 0, errors, warnings };
}

function fallbackPlan(desired) {
  const steps = [
    { title: "Snapshot current routing", detail: "Save a provider rollback point before changing profiles or routes.", kind: "snapshot" },
    { title: `Set default path to ${desired.defaultLink === "wifi" ? "Wi-Fi" : "Ethernet"}`, detail: "The other link must not claim the default route.", kind: "default-path" },
  ];
  for (const rule of desired.rules.filter((item) => item.enabled)) {
    const cidr = parseCidr(rule.destination);
    steps.push({ title: `Route ${cidr ? cidr.canonical : rule.destination} via ${rule.link === "wifi" ? "Wi-Fi" : "Ethernet"}`, detail: rule.gateway === "direct" ? "on-link (direct)" : rule.gateway === "auto" ? "link gateway (auto)" : `via ${rule.gateway}`, kind: "flow-rule" });
  }
  steps.push({ title: "Verify effective routes", detail: "Re-read default routing and each enabled rule after apply.", kind: "verify" });
  return {
    platform: "browser", provider: "static-demo", safe: true, steps,
    commands: desired.rules.filter((item) => item.enabled).map((rule) => `# ${rule.destination} -> ${rule.link} ${rule.gateway}`),
    note: "Browser demo plan only. Native provider commands appear when running through Tauri.",
  };
}

async function fallbackInvoke(command, args) {
  if (command === "get_snapshot") return fallbackSnapshot();
  if (command === "validate_plan") return fallbackValidate(args.desired);
  if (command === "preview_target") {
    const request = args.request;
    const target = parseIp(request.target);
    if (target === null) throw new Error("Enter a valid IPv4 address.");
    let best = null;
    for (const rule of request.rules.filter((item) => item.enabled)) {
      const cidr = parseCidr(rule.destination);
      if (!cidr || cidr.prefix === 0) continue;
      if ((target & cidr.mask) >>> 0 !== cidr.network) continue;
      if (!best || cidr.prefix > best.cidr.prefix) best = { rule, cidr };
    }
    const linkKind = best ? best.rule.link : request.defaultLink;
    const link = request.links.find((item) => item.kind === linkKind);
    if (!link) throw new Error(`Interface not available: ${linkKind}`);
    const gateway = best ? (best.rule.gateway === "direct" ? null : best.rule.gateway === "auto" ? link.gateway : best.rule.gateway) : link.gateway;
    return {
      target: request.target.trim(), link: linkKind, iface: link.interface,
      gateway, source: (link.ipv4 || "").split("/")[0] || null,
      matched: best ? `rule ${best.cidr.canonical}` : "default route",
      matchedDestination: best ? best.cidr.canonical : "default",
      defaultRoute: !best,
      via: best && gateway === null ? "on-link" : `via ${gateway || "gateway"}`,
    };
  }
  if (command === "dry_run_plan") return fallbackPlan(args.desired);
  if (command === "apply_plan" || command === "rollback") {
    throw new Error("Provider apply/rollback is not implemented in the architecture scaffold yet.");
  }
  throw new Error(`Unknown command: ${command}`);
}

function linkLabel(kind) {
  return kind === "wifi" ? "Wi-Fi" : "Ethernet";
}

function linkIcon(kind) {
  if (kind === "wifi") {
    return '<svg viewBox="0 0 20 20" fill="none" aria-hidden="true"><path d="M3.2 7.4a9.6 9.6 0 0 1 13.6 0M5.8 10.2a6 6 0 0 1 8.4 0M8.4 13a2.4 2.4 0 0 1 3.2 0" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/><circle cx="10" cy="15.6" r="1" fill="currentColor"/></svg>';
  }
  return '<svg viewBox="0 0 20 20" fill="none" aria-hidden="true"><rect x="3" y="6" width="14" height="8" rx="2" stroke="currentColor" stroke-width="1.5"/><path d="M6.5 10h7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>';
}

function statusIcon(isAvailable) {
  if (isAvailable) {
    return '<svg viewBox="0 0 16 16" fill="none" aria-hidden="true"><path d="m3.5 8.4 2.7 2.7 6.3-6.3" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  }
  return '<svg viewBox="0 0 16 16" fill="none" aria-hidden="true"><path d="m4.2 4.2 7.6 7.6M11.8 4.2l-7.6 7.6" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/></svg>';
}

function currentDesired() {
  return { defaultLink: state.defaultLink, rules: state.rules, links: state.links };
}

function renderSnapshot() {
  const snapshot = state.snapshot;
  $("#platform-badge").textContent = snapshot ? snapshot.platform : "loading…";
  $("#provider-badge").textContent = snapshot ? snapshot.provider : "provider";
  $("#scaffold-note").textContent = snapshot ? snapshot.scaffoldNote : "";
  const readOnly = snapshot?.readOnly !== false;
  const badge = $("#read-only-badge");
  badge.textContent = readOnly ? "read-only scaffold" : "live";
  badge.className = `badge ${readOnly ? "warning" : ""}`;
  renderCapabilities();
}

function renderLinks() {
  const container = $("#links-list");
  container.innerHTML = "";
  if (state.links.length === 0) {
    container.innerHTML = '<div class="empty">No links discovered by this provider scaffold yet.<br>Platform discovery arrives in the next milestone.</div>';
  }
  for (const link of state.links) {
    const selected = state.defaultLink === link.kind;
    const card = document.createElement("div");
    card.className = `link-card ${selected ? "selected" : ""} ${link.connected ? "" : "offline"}`;
    card.tabIndex = 0;
    card.setAttribute("role", "button");
    card.setAttribute("aria-pressed", selected ? "true" : "false");
    card.setAttribute("aria-label", `Use ${link.label || linkLabel(link.kind)} as default path`);
    const badges = [];
    if (selected) badges.push('<span class="mini-badge default">Default path</span>');
    if (!link.connected) badges.push('<span class="mini-badge">Offline</span>');
    if (link.usbTether) badges.push('<span class="mini-badge warn">USB tether</span>');
    if (link.metered) badges.push('<span class="mini-badge warn">Metered</span>');
    card.innerHTML = `
      <div class="link-top">
        <div class="link-name">
          <span class="link-type-icon">${linkIcon(link.kind)}</span>
          <span>${escapeHtml(link.label || linkLabel(link.kind))}</span>
        </div>
        <div class="link-badges">${badges.join("")}</div>
      </div>
      <div class="link-interface">${escapeHtml(link.interface || "—")}</div>
      <div class="link-meta">
        <span class="meta-label">IPv4 address</span>
        <span class="meta-value">${escapeHtml(link.ipv4 || "—")}</span>
        <span class="meta-label">Subnet</span>
        <span class="meta-value">${escapeHtml(link.subnet || "—")}</span>
        <span class="meta-label">Gateway</span>
        <span class="meta-value">${escapeHtml(link.gateway || "—")}</span>
      </div>`;
    const selectLink = () => {
      state.defaultLink = link.kind;
      state.lastPlan = null;
      renderAll();
      refreshValidation();
    };
    card.addEventListener("click", selectLink);
    card.addEventListener("keydown", (event) => {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        selectLink();
      }
    });
    container.appendChild(card);
  }
}


function renderDefaultPath() {
  const container = $("#default-path");
  container.innerHTML = "";
  const kinds = [...new Set([...state.links.map((link) => link.kind), "wifi", "ethernet"])];
  for (const kind of kinds) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = `btn ${state.defaultLink === kind ? "selected" : ""}`;
    button.setAttribute("aria-pressed", state.defaultLink === kind ? "true" : "false");
    button.innerHTML = `${linkIcon(kind)}<span>${linkLabel(kind)}</span>`;
    button.addEventListener("click", () => {
      state.defaultLink = kind;
      state.lastPlan = null;
      renderAll();
      refreshValidation();
    });
    container.appendChild(button);
  }
  const defaultLink = state.links.find((link) => link.kind === state.defaultLink);
  $("#default-hint").textContent = defaultLink
    ? `Unmatched traffic uses ${linkLabel(state.defaultLink)} (${defaultLink.gateway || "no gateway"}); the other link gets never-default / a higher metric.`
    : `Unmatched traffic uses ${linkLabel(state.defaultLink)}. No live link details from this provider yet.`;
}


function renderRules() {
  const container = $("#rules-list");
  container.innerHTML = "";
  if (state.rules.length === 0) {
    container.innerHTML = '<div class="empty">No flow rules yet — everything follows the default path.</div>';
  }
  state.rules.forEach((rule, index) => {
    const row = document.createElement("div");
    row.className = `rule-row ${rule.enabled ? "" : "disabled"}`;

    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.className = "rule-check";
    checkbox.checked = rule.enabled;
    checkbox.title = rule.enabled ? "Disable rule" : "Enable rule";
    checkbox.setAttribute("aria-label", `Enable rule ${rule.destination}`);
    checkbox.addEventListener("change", () => {
      rule.enabled = checkbox.checked;
      state.lastPlan = null;
      renderAll();
      refreshValidation();
    });

    const dest = document.createElement("span");
    dest.className = "rule-dest";
    dest.textContent = rule.destination;

    const link = document.createElement("span");
    link.className = `rule-link ${rule.link}`;
    link.textContent = linkLabel(rule.link);

    const gw = document.createElement("span");
    gw.className = "rule-gw";
    gw.title = rule.gateway === "direct" ? "On-link (direct)" : rule.gateway === "auto" ? "Link gateway (auto)" : `Next hop ${rule.gateway}`;
    gw.textContent = rule.gateway === "direct" ? "direct" : rule.gateway === "auto" ? "auto" : `via ${rule.gateway}`;

    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "btn icon-btn";
    remove.title = "Remove rule";
    remove.setAttribute("aria-label", `Remove rule ${rule.destination}`);
    remove.innerHTML = '<svg viewBox="0 0 16 16" fill="none" width="14" height="14" aria-hidden="true"><path d="M4 4l8 8M12 4l-8 8" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>';
    remove.addEventListener("click", () => {
      state.rules.splice(index, 1);
      state.lastPlan = null;
      renderAll();
      refreshValidation();
    });

    row.append(checkbox, dest, link, gw, remove);
    container.appendChild(row);
  });
}


function renderCapabilities() {
  const container = $("#capabilities");
  const capabilities = state.snapshot?.capabilities;
  container.innerHTML = "";
  if (!capabilities) return;
  const labels = [
    ["flowRules", "Flow rules"],
    ["usbTetherDetection", "USB tether detection"],
    ["enterpriseWifi", "Enterprise Wi-Fi"],
    ["ipv6Details", "IPv6 details"],
    ["dnsSplit", "Split DNS"],
    ["rollback", "Rollback"],
    ["requiresElevation", "Needs elevation"],
  ];
  for (const [key, label] of labels) {
    const value = Boolean(capabilities[key]);
    const item = document.createElement("div");
    item.className = "cap-item";
    item.innerHTML = `<span>${label}</span><span class="cap-state ${value ? "yes" : "no"}">${statusIcon(value)}<span>${value ? "yes" : "no"}</span></span>`;
    container.appendChild(item);
  }
}


function renderWarnings(report) {
  const box = $("#warnings");
  if (!report || (!report.errors.length && !report.warnings.length)) {
    box.classList.add("hidden");
    box.innerHTML = "";
    return;
  }
  box.classList.remove("hidden");
  const lines = [];
  for (const error of report.errors) lines.push(`✕ ${escapeHtml(error)}`);
  for (const warning of report.warnings) lines.push(`⚠ ${escapeHtml(warning)}`);
  box.innerHTML = lines.join("<br>");
}

function renderPlan() {
  const stepsBox = $("#plan-steps");
  const commandsBox = $("#plan-commands");
  if (!state.lastPlan) {
    stepsBox.innerHTML = '<div class="empty">Run a dry-run to preview provider steps without changing the system.</div>';
    commandsBox.classList.add("hidden");
    commandsBox.textContent = "";
    return;
  }
  stepsBox.innerHTML = "";
  state.lastPlan.steps.forEach((step, index) => {
    const row = document.createElement("div");
    row.className = "plan-step";
    row.innerHTML = `<span class="plan-step-index">${String(index + 1).padStart(2, "0")}</span><div><div class="plan-step-title">${escapeHtml(step.title)}</div><div class="plan-step-detail">${escapeHtml(step.detail)}</div></div>`;
    stepsBox.appendChild(row);
  });
  if (state.lastPlan.commands?.length) {
    commandsBox.classList.remove("hidden");
    commandsBox.textContent = state.lastPlan.commands.join("\n");
  } else {
    commandsBox.classList.add("hidden");
    commandsBox.textContent = "";
  }
}


function renderAll() {
  renderSnapshot();
  renderLinks();
  renderDefaultPath();
  renderRules();
  renderPlan();
}

function showNotice(message, isError = false) {
  const box = $("#notice");
  if (!message) {
    box.classList.add("hidden");
    box.textContent = "";
    return;
  }
  box.classList.remove("hidden");
  box.classList.toggle("error", isError);
  box.textContent = message;
}

async function refreshValidation() {
  try {
    const report = await invoke("validate_plan", { desired: currentDesired() });
    renderWarnings(report);
  } catch (error) {
    renderWarnings({ errors: [String(error)], warnings: [] });
  }
}

async function refreshSnapshot() {
  try {
    const snapshot = await invoke("get_snapshot");
    state.snapshot = snapshot;
    state.links = snapshot.links || [];
    state.defaultLink = snapshot.defaultLink || state.defaultLink;
    renderAll();
    await refreshValidation();
  } catch (error) {
    showNotice(String(error), true);
  }
}

async function runPreview() {
  const target = $("#preview-target").value.trim();
  const resultBox = $("#preview-result");
  showNotice("");
  try {
    const result = await invoke("preview_target", {
      request: { target, defaultLink: state.defaultLink, rules: state.rules, links: state.links },
    });
    resultBox.className = "result ok";
    resultBox.textContent = `${result.target} → ${result.via} dev ${result.iface}\n${result.link === "wifi" ? "Wi-Fi" : "Ethernet"} · source ${result.source || "—"} · matched ${result.matched}`;
  } catch (error) {
    resultBox.className = "result error";
    resultBox.textContent = String(error);
  }
}

async function runPlan() {
  showNotice("");
  try {
    const plan = await invoke("dry_run_plan", { desired: currentDesired() });
    state.lastPlan = plan;
    renderPlan();
    showNotice(plan.note);
  } catch (error) {
    showNotice(String(error), true);
  }
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[char]);
}

function wireEvents() {
  $("#refresh-btn").addEventListener("click", refreshSnapshot);
  $("#preview-btn").addEventListener("click", runPreview);
  $("#preview-target").addEventListener("keydown", (event) => {
    if (event.key === "Enter") runPreview();
  });
  document.querySelectorAll(".quick-targets button").forEach((button) => {
    button.addEventListener("click", () => {
      $("#preview-target").value = button.dataset.target || "";
      runPreview();
    });
  });
  $("#plan-btn").addEventListener("click", runPlan);
  $("#add-rule-form").addEventListener("submit", (event) => {
    event.preventDefault();
    const destination = $("#rule-destination").value.trim();
    const link = $("#rule-link").value;
    const gateway = $("#rule-gateway").value.trim() || "direct";
    if (!destination) {
      showNotice("Enter a destination IP or CIDR.", true);
      return;
    }
    state.rules.push({ destination, link, gateway, enabled: true });
    $("#rule-destination").value = "";
    state.lastPlan = null;
    showNotice("");
    renderAll();
    refreshValidation();
  });
}

wireEvents();
refreshSnapshot();
