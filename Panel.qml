import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "components"

// Splitwire — dual-network control from the Omarchy bar.
//
// One bar glyph, one card. The card reads the live NetworkManager state on
// open, wires a form to the helper's validator, and shows every apply step as
// the helper reports it. Wi-Fi keeps the internet; the cable carries the
// internal ranges.
Panel {
  id: root

  moduleName: "rezydev.splitwire"
  ipcTarget: "rezydev.splitwire"
  manageIpc: false

  implicitWidth: barSlot.implicitWidth
  implicitHeight: barSlot.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The panel answers its own target so scripts can drive it as well as the
  // mouse: splitwire applyCurrent after choosing a mode is the same path the
  // Apply button takes.
  ShellIpc {
    target: "rezydev.splitwire"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function refresh() { root.refresh() }
    function applyCurrent() { root.beginApply() }
    function restore() { root.beginRestore() }
    function switchProfile(name: string) { root.switchProfile(name) }
    function deleteProfile(name: string) { root.deleteProfile(name) }
    function loadProfile(name: string) { root.loadProfile(name) }
    function handOffDns() { root.handOffDns() }
    function openWifi() { root.open(); root.openWifiPage() }
    function closeWifi() { root.closeWifiPage() }
    function setPriority(which: string) {
      root.routePriority = String(which) === "ethernet" ? "ethernet" : "wifi"
      root.markEdited()
    }
  }

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/+$/, ""))
  readonly property string helperPath: root.pluginDir + "/bin/splitwire"

  // ------------------------------------------------------------------- state

  property var snap: ({})
  property bool scanning: false
  property bool scanQueued: false
  property bool scanFailed: false
  property string scanError: ""
  property string selectedIface: ""

  // form
  property string mode: "split"
  property string address: ""
  property string gateway: ""
  property string routes: ""
  property string dns: ""
  property string dnsSearch: ""
  property string routePriority: "wifi"
  property bool dnsAll: true
  property string profileLabel: ""
  property string loadedProfileName: ""
  property string switchingProfile: ""
  property string deletingProfile: ""
  property string deletingName: ""
  property bool autoconnect: true
  property bool disableIpv6: false
  property bool noDefault: false
  property string prefixChoice: "auto"
  property bool advancedOpen: false
  property bool formDirty: false

  // validation
  property var checkResult: ({ ok: false, errors: [], warnings: [], notes: [], derived: {} })
  property bool checking: false
  property bool checkReady: false

  // apply / restore
  property string phase: "idle" // idle | applying | done | error | restoring | restored
  property var applySteps: []
  property var applyResult: ({})
  property string notice: ""
  property bool noticeError: false
  property bool confirmDown: false
  property bool handingOffDns: false
  property bool showDnsIpv6: false
  property bool showEthernetIpv6: false
  property bool showWifiInfoIpv6: false

  // wi-fi
  property string page: "ethernet"
  property var wifi: ({})
  property bool wifiScanning: false
  property bool wifiScanQueued: false
  property bool wifiScanFull: false
  property bool wifiScanQueuedFull: false
  property bool wifiAutoRescanned: false
  property string wifiError: ""
  property string wifiIface: ""
  property string wifiSsid: ""
  property string wifiSecurity: "wpa-psk"
  property string wifiPassword: ""
  property string wifiEap: "peap"
  property string wifiIdentity: ""
  property string wifiAnonymousIdentity: ""
  property string wifiPhase2Auth: "mschapv2"
  property string wifiCaCert: ""
  property string wifiDomainSuffixMatch: ""
  property bool wifiSystemCaCerts: true
  property string wifiClientCert: ""
  property string wifiPrivateKey: ""
  property string wifiPrivateKeyPassword: ""
  property bool wifiHidden: false
  property bool wifiStatic: false
  property string wifiAddress: ""
  property string wifiGateway: ""
  property string wifiDns: ""
  property bool wifiBusy: false
  property bool wifiFormOpen: false
  property bool wifiAdvOpen: false
  property bool wifiIpBusy: false
  property string wifiNotice: ""
  property bool wifiNoticeError: false
  property string wifiIpNotice: ""
  property bool wifiIpNoticeError: false
  property string wifiSwitchingName: ""
  property string wifiDeletingName: ""
  property bool wifiConfirmDown: false
  property bool wifiRevertBusy: false
  property string wifiProfileLabel: ""
  property bool wifiAutoconnect: true
  property bool wifiKeepPassword: false
  property string wifiRoutes: ""
  property string wifiDnsSearch: ""
  property bool wifiDnsAll: false
  property bool wifiNoDefault: false
  property bool wifiShowSaved: false
  property string wifiEditingProfile: ""
  property string wifiLoadedSavedName: ""
  property string wifiEditingIface: ""
  property string wifiSettingsLoading: ""
  property bool wifiPasswordRevealed: false

  // --------------------------------------------------------------- live data

  readonly property var interfaces: snap.interfaces || []
  readonly property var selectedDevice: {
    var list = root.interfaces
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === root.selectedIface) return list[i]
    }
    return list.length > 0 ? list[0] : null
  }
  readonly property var defaultRoute: snap.default || null
  readonly property var systemDnsV4: {
    var list = root.snap.dns && root.snap.dns.servers ? root.snap.dns.servers : []
    return list.filter(function(server) { return String(server).indexOf(":") < 0 })
  }
  readonly property var systemDnsV6: {
    var list = root.snap.dns && root.snap.dns.servers ? root.snap.dns.servers : []
    return list.filter(function(server) { return String(server).indexOf(":") >= 0 })
  }
  readonly property bool ethernetHasIpv6: {
    var list = root.interfaces || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].ipv6 && list[i].ipv6.length > 0) return true
    }
    return false
  }
  readonly property bool wifiHasIpv6: {
    var device = root.wifiSelectedDevice
    if (!device) return false
    return !!((device.ipv6 && device.ipv6.length > 0)
      || (device.gateway6 && String(device.gateway6) !== "")
      || (device.dns6 && device.dns6.length > 0))
  }
  readonly property var profileList: {
    var list = snap.profiles || []
    var result = []
    for (var i = 0; i < list.length; i++) {
      if (!selectedIface || !list[i].iface || list[i].iface === selectedIface) result.push(list[i])
    }
    return result
  }
  readonly property string activeProfileName: selectedDevice && selectedDevice.profile ? selectedDevice.profile.name : ""
  readonly property var fallbackProfile: {
    var list = profileList
    var fallback = null
    for (var i = 0; i < list.length; i++) {
      if (list[i].autoconnect) return list[i]
      if (!fallback) fallback = list[i]
    }
    return fallback
  }
  readonly property var loadedProfile: {
    if (loadedProfileName === "") return null
    var list = snap.profiles || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === loadedProfileName) return list[i]
    }
    return null
  }
  readonly property var shownProfile: loadedProfile
    ? loadedProfile
    : (selectedDevice && selectedDevice.profile ? selectedDevice.profile : fallbackProfile)

  readonly property string profileHint: {
    var target = Model.fitName(profileLabel, selectedIface)
    var exists = false
    var list = snap.profiles || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === target) { exists = true; break }
    }
    return strings.t(exists ? "hint.profileUpdate" : "hint.profileCreate").arg(target)
  }
  readonly property var rollback: snap.rollback || ({ available: false })
  readonly property var defaultOnOther: !!(defaultRoute && selectedDevice && defaultRoute.dev !== selectedDevice.name)
  readonly property bool busy: phase === "applying" || phase === "restoring"

  readonly property string barGlyph: {
    var device = root.selectedDevice
    if (!device) return "\u{F0319}"
    if (device.carrier === false) return "\u{F0319}"
    return device.connected ? "\u{F0318}" : "\u{F0200}"
  }

  readonly property string barLabel: {
    var device = root.selectedDevice
    if (!device) return ""
    var labelMode = String(root.setting("labelMode", "none"))
    if (labelMode === "address" && device.ipv4 && device.ipv4.length > 0) return Model.shortAddress(device.ipv4[0])
    if (labelMode === "speed" && device.speed) return Model.formatSpeed(device.speed)
    if (labelMode === "mode" && root.shownProfile) return Model.modeLabel(root.shownProfile.mode)
    return ""
  }

  readonly property string tooltipText: {
    if (scanFailed) return "Splitwire · helper error"
    var device = root.selectedDevice
    if (!device) return "Splitwire · no ethernet port"
    var state = root.shownProfile ? Model.modeLabel(root.shownProfile.mode) : (device.connected ? "Linked" : "No profile")
    return "Splitwire · " + device.name + " · " + state + (device.carrier === false ? " · cable unplugged" : "")
  }

  // ------------------------------------------------------------- form derived

  readonly property var parsedAddress: Model.parseAddress(address)
  readonly property int effectivePrefix: {
    if (parsedAddress.prefix !== null) return parsedAddress.prefix
    if (prefixChoice !== "auto") return Number(prefixChoice)
    return Model.inferPrefix(parsedAddress.ip, gateway)
  }
  readonly property var subnet: parsedAddress.ok ? Model.subnetInfo(parsedAddress.ip, effectivePrefix) : null
  readonly property bool needsAddress: mode !== "dhcp"
  readonly property bool canApply: checkResult.ok === true && !checking && !busy && selectedDevice !== null
  readonly property var checkErrors: checkResult.errors || []
  readonly property var checkWarnings: checkResult.warnings || []
  readonly property var checkNotes: checkResult.notes || []

  readonly property string subnetHint: {
    if (!subnet) return ""
    return strings.t("hint.subnet").arg(subnet.first).arg(subnet.last)
  }

  readonly property bool dnsSet: dns.trim() !== ""
  readonly property string priorityHint: routePriority === "ethernet"
    ? strings.t("hint.priorityEthernet")
    : strings.t("hint.priorityWifi")
  readonly property bool dnsOverrideActive: snap.systemDnsOverride === true
  readonly property string dnsProblem: {
    if (!dnsSet) return ""
    if (dnsOverrideActive) return strings.t("problem.dnsOverride")
    if (!dnsAll && dnsSearch.trim() === "") return strings.t("problem.dnsNoDomain")
    return ""
  }
  readonly property string dnsFieldHint: {
    if (shownProfile && shownProfile.dnsDrift && !formDirty) return strings.t("hint.dnsDrift")
    return ""
  }
  readonly property string dnsToggleHint: {
    if (!dnsSet) return ""
    if (dnsOverrideActive) return dnsAll ? strings.t("hint.dnsAllBlocked") : strings.t("hint.dnsOverride")
    if (dnsAll) return strings.t("hint.dnsAll")
    if (dnsSearch.trim() !== "") return strings.t("hint.dnsDomain").arg(dnsSearch.trim())
    return strings.t("hint.dnsNoDomain")
  }

  // ------------------------------------------------------------------- wi-fi

  readonly property var wifiDevices: wifi.devices || []
  readonly property var wifiDeviceOptions: {
    var options = []
    var list = wifiDevices
    for (var i = 0; i < list.length; i++) {
      options.push({
        value: list[i].name,
        label: list[i].name + (list[i].connected ? " · " + strings.t("state.connected") : "")
      })
    }
    return options
  }
  readonly property var wifiSelectedDevice: {
    var list = wifiDevices
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === wifiIface) return list[i]
    }
    return list.length > 0 ? list[0] : null
  }
  readonly property var wifiNetworks: {
    var list = wifi.networks || []
    var result = []
    for (var i = 0; i < list.length; i++) {
      if (wifiIface === "" || list[i].device === wifiIface) result.push(list[i])
    }
    return result
  }
  // The active network already has its own card; keep it out of the list.
  readonly property var wifiAvailableNetworks: {
    var list = wifiNetworks
    var result = []
    for (var i = 0; i < list.length; i++) {
      if (!list[i].inUse) result.push(list[i])
    }
    return result
  }
  readonly property var wifiProfiles: wifi.profiles || []
  readonly property var wifiProfileBySsid: {
    var map = ({})
    var list = wifiProfiles
    for (var i = 0; i < list.length; i++) {
      if (list[i].ssid) map[list[i].ssid] = list[i]
    }
    return map
  }
  readonly property string wifiStatusText: {
    if (wifiDevices.length === 0) {
      if (wifiScanning) return strings.t("wifi.scanning")
      return wifiError !== "" ? strings.t("wifi.scanError").arg(wifiError) : strings.t("wifi.noDevice")
    }
    var device = wifiSelectedDevice
    if (!device) return strings.t("wifi.noDevice")
    if (device.connected) return strings.t("wifi.connected").arg(device.ssid || device.connection || device.name)
    return strings.t("wifi.notConnected")
  }
  readonly property string wifiDetailText: {
    var device = wifiSelectedDevice
    if (!device || !device.connected) return ""
    var parts = []
    if (device.ipv4 && device.ipv4.length > 0) parts.push(device.ipv4[0])
    if (device.gateway) parts.push("gw " + device.gateway)
    if (device.dns && device.dns.length > 0) parts.push("DNS " + device.dns.join(", "))
    if (device.method === "manual") parts.push(strings.t("wifi.static"))
    else if (device.method) parts.push(strings.t("wifi.dhcp"))
    return parts.join(" · ")
  }
  readonly property var wifiParsedAddress: Model.parseAddress(wifiAddress)
  readonly property int wifiEffectivePrefix: {
    if (wifiParsedAddress.prefix !== null) return wifiParsedAddress.prefix
    return Model.inferPrefix(wifiParsedAddress.ip, wifiGateway)
  }
  readonly property var wifiSubnet: wifiParsedAddress.ok
    ? Model.subnetInfo(wifiParsedAddress.ip, wifiEffectivePrefix)
    : null
  readonly property string wifiSubnetHint: wifiSubnet
    ? strings.t("hint.subnet").arg(wifiSubnet.first).arg(wifiSubnet.last)
    : ""
  readonly property bool wifiCanConnect: wifiSelectedDevice !== null && wifiSsid.trim() !== "" && !wifiBusy
  readonly property bool wifiConnected: wifiSelectedDevice !== null && wifiSelectedDevice.connected === true
  readonly property bool wifiCommandBusy: wifiCommandHelper.running
  readonly property var wifiRollback: snap.wifiRollback || ({ available: false })
  readonly property string wifiProfileHint: {
    var target = Model.fitName(wifiProfileLabel.trim() || wifiSsid.trim() || "wifi", "wifi")
    var exists = false
    var list = wifi.profiles || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === target) { exists = true; break }
    }
    return strings.t(exists ? "hint.profileUpdate" : "hint.profileCreate").arg(target)
  }
  readonly property bool internetFallbackActive: {
    var def = root.defaultRoute
    if (!root.wifiConnected || !def || !def.dev) return false
    var eth = root.selectedDevice
    if (!eth) return true
    if (eth.name === def.dev) return false
    return eth.carrier === false || eth.connected !== true || eth.state === "unavailable"
  }
  readonly property string internetFallbackText: strings.t("banner.fallback").arg(
    root.defaultRoute && root.defaultRoute.dev ? root.defaultRoute.dev : ""
  )
  readonly property string wifiFormTitle: {
    if (wifiFormOpen && wifiLoadedSavedName !== "") {
      return strings.t("wifi.form.settingsTitle").arg(wifiSsid.trim() || wifiLoadedSavedName)
    }
    if (wifiHidden && wifiSsid.trim() === "") return strings.t("wifi.form.hiddenTitle")
    var name = wifiSsid.trim() || (wifiSelectedDevice && wifiSelectedDevice.ssid) || ""
    return name !== "" ? strings.t("wifi.form.title").arg(name) : strings.t("wifi.connect")
  }
  readonly property var wifiInfoRows: {
    var device = wifiSelectedDevice
    if (!device || !device.connected) return []
    var rows = []
    var freq = device.frequency || ""
    var band = device.band || ""
    var bandText = band !== "" && freq !== "" ? band + " (" + freq + ")" : (band || freq || "—")
    rows.push({ label: strings.t("wifi.ssid"), value: device.ssid || "—" })
    rows.push({ label: strings.t("wifi.info.bssid"), value: device.bssid || "—" })
    rows.push({
      label: strings.t("wifi.info.channel"),
      value: device.channel !== undefined && device.channel !== null && String(device.channel) !== ""
        ? String(device.channel)
        : "—"
    })
    rows.push({ label: strings.t("wifi.info.band"), value: bandText })
    rows.push({
      label: strings.t("wifi.info.signal"),
      value: device.signal !== undefined && device.signal !== null ? String(device.signal) + "%" : "—"
    })
    rows.push({ label: strings.t("wifi.security"), value: device.security ? String(device.security) : strings.t("wifi.open") })
    if (device.rate && String(device.rate) !== "") rows.push({ label: strings.t("wifi.info.rate"), value: String(device.rate) })
    rows.push({
      label: strings.t("wifi.info.interface"),
      value: device.name + (device.mac ? " · " + device.mac : "")
    })
    rows.push({ label: strings.t("label.profile"), value: device.connection || "—" })
    var ipv6 = root.showWifiInfoIpv6
    rows.push({ label: strings.t("label.address"), value: ipv6
      ? (device.ipv6 && device.ipv6.length > 0 ? device.ipv6.join(", ") : "—")
      : (device.ipv4 && device.ipv4.length > 0 ? device.ipv4.join(", ") : "—") })
    rows.push({ label: strings.t("label.gateway"), value: ipv6 ? (device.gateway6 || "—") : (device.gateway || "—") })
    rows.push({ label: strings.t("label.dns"), value: ipv6
      ? (device.dns6 && device.dns6.length > 0 ? device.dns6.join(", ") : "—")
      : (device.dns && device.dns.length > 0 ? device.dns.join(", ") : "—") })
    var search = ipv6 ? device.dnsSearch6 : device.dnsSearch
    if (search && search.length > 0) {
      rows.push({ label: strings.t("label.search"), value: search.join(" ") })
    }
    var routes = ipv6 ? device.routes6 : device.routes
    if (routes && routes.length > 0) {
      rows.push({ label: strings.t("label.routes"), value: routes.join(", ") })
    }
    rows.push({
      label: ipv6 ? strings.t("wifi.info.defaultRouteSetting") : strings.t("wifi.info.defaultRoute"),
      value: (ipv6 ? device.neverDefault6 : device.neverDefault)
        ? strings.t("wifi.info.neverDefault")
        : strings.t("wifi.info.takesDefault")
    })
    var metric = ipv6 ? device.metric6 : device.metric
    if (metric !== undefined && metric !== null && Number(metric) >= 0) {
      rows.push({ label: strings.t("wifi.info.metric"), value: String(metric) })
    }
    var method = ipv6 ? device.method6 : device.method
    rows.push({
      label: strings.t("wifi.info.addressing"),
      value: ipv6
        ? (method === "manual" ? strings.t("wifi.static")
          : (method === "auto" || method === "dhcp" ? strings.t("wifi.ipv6Auto")
            : (method || "—")))
        : (method === "manual" ? strings.t("wifi.static")
          : (method ? strings.t("wifi.dhcp") : "—"))
    })
    return rows
  }
  readonly property string wifiLauncherSubtitle: {
    if (wifiScanning && wifiDevices.length === 0) return strings.t("wifi.scanning")
    var device = wifiSelectedDevice
    if (device && device.connected) {
      var mode = device.method === "manual"
        ? strings.t("wifi.static")
        : (device.method === "auto" ? strings.t("wifi.dhcpShort") : "")
      return strings.t("state.connected") + (mode !== "" ? " · " + mode : "")
    }
    if (device) {
      var count = wifiAvailableNetworks.length
      return strings.t("wifi.notConnected") + (count > 0 ? " · " + strings.t("wifi.networkCount").arg(count) : "")
    }
    return strings.t("wifi.noDevice")
  }

  readonly property string validationLine: {
    if (!selectedDevice) return strings.t("status.noInterface")
    if (checking) return strings.t("status.checking")
    if (checkErrors.length > 0) return checkErrors[0]
    if (checkWarnings.length > 0) {
      // The DNS block already carries the override/no-domain explanation and
      // its fix button; repeating it under the buttons is noise.
      for (var i = 0; i < checkWarnings.length; i++) {
        var warning = String(checkWarnings[i])
        if (root.dnsProblem !== "" && (warning.indexOf("global-dns") >= 0 || warning.indexOf("system-wide DNS") >= 0 || warning.indexOf("route to a domain") >= 0)) continue
        return warning
      }
    }
    if (!checkReady) return needsAddress && address.trim() === "" ? strings.t("status.noAddress") : ""
    if (mode === "split" || mode === "isolated") return strings.t("status.readySplit")
    if (mode === "internet") return strings.t("status.readyInternet")
    return strings.t("status.ready")
  }

  readonly property color validationColor: {
    if (checking) return Commons.Color.muted
    if (checkErrors.length > 0) return Commons.Color.urgent
    if (checkWarnings.length > 0) return Commons.Color.warning
    if (checkReady) return Commons.Color.accent
    return Commons.Color.muted
  }

  readonly property string validationGlyph: {
    if (checking) return "\u{F0772}"
    if (checkErrors.length > 0) return "\u{F0159}"
    if (checkWarnings.length > 0) return "\u{F0026}"
    if (checkReady) return "\u{F012C}"
    return "\u{F0142}"
  }

  // ---------------------------------------------------------------- lifecycle

  Component.onCompleted: root.refresh()

  onOpenedChanged: {
    if (opened) {
      if (phase === "done" || phase === "restored") phase = "idle"
      page = "ethernet"
      wifiFormOpen = false
      wifiAdvOpen = false
      wifiNotice = ""
      wifiIpNotice = ""
      clearWifiSecret()
      showDnsIpv6 = false
      showEthernetIpv6 = false
      showWifiInfoIpv6 = false
      root.refresh()
      root.refreshWifi()
      focusTimer.restart()
    } else {
      clearWifiSecret()
    }
    confirmDown = false
  }

  Timer {
    id: pollTimer
    interval: Math.max(3, Number(root.setting("pollSeconds", 8))) * 1000
    running: Number(root.setting("pollSeconds", 8)) > 0
    repeat: true
    onTriggered: {
      if (root.busy) return
      root.refresh(true)
      if (root.opened && root.page === "wifi" && !root.wifiFormOpen && !root.wifiScanning) root.refreshWifi()
    }
  }

  // Focus after the layer surface has actually mapped. A callLater from the
  // open handler runs before Wayland commits the new surface, so the field
  // would take focus into a window that did not exist yet.
  Timer {
    id: focusTimer
    interval: 140
    repeat: false
    onTriggered: {
      var target = root.mode === "dhcp" ? dnsField.input : addressField.input
      if (!target) return
      popup.focusTarget = target
      target.forceActiveFocus()
    }
  }

  Connections {
    target: popup
    function onBackingWindowVisibleChanged() {
      if (popup.open && popup.backingWindowVisible) focusTimer.restart()
    }
  }

  Timer {
    id: checkTimer
    interval: 340
    repeat: false
    onTriggered: root.runCheck()
  }

  Timer {
    id: noticeTimer
    interval: 5000
    repeat: false
    onTriggered: root.notice = ""
  }

  Timer {
    id: deleteConfirmTimer
    interval: 3200
    repeat: false
    onTriggered: root.deletingProfile = ""
  }

  Timer {
    id: confirmTimer
    interval: 4000
    repeat: false
    onTriggered: root.confirmDown = false
  }

  Timer {
    id: wifiConfirmTimer
    interval: 4000
    repeat: false
    onTriggered: root.wifiConfirmDown = false
  }

  Timer {
    id: wifiDeleteConfirmTimer
    interval: 3200
    repeat: false
    onTriggered: root.wifiDeletingName = ""
  }

  // ------------------------------------------------------------------ helper

  function refresh(silent) {
    if (scanHelper.running) {
      scanQueued = true
      return
    }
    scanning = !silent
    scanHelper.start([helperPath, "snapshot", "--light", "--heal", "--fallback"])
  }

  function ensureInterface() {
    var wanted = String(root.setting("interface", "") || "")
    var exists = false
    for (var i = 0; i < root.interfaces.length; i++) {
      if (root.interfaces[i].name === wanted && wanted !== "") exists = true
    }
    if (wanted !== "" && exists) {
      if (root.selectedIface !== wanted) root.selectedIface = wanted
      return
    }
    for (var j = 0; j < root.interfaces.length; j++) {
      if (root.interfaces[j].name === root.selectedIface) return
    }
    var pick = ""
    for (var k = 0; k < root.interfaces.length; k++) {
      if (root.interfaces[k].connected) { pick = root.interfaces[k].name; break }
    }
    if (pick === "" && root.interfaces.length > 0) pick = root.interfaces[0].name
    root.selectedIface = pick
  }

  function hydrate(force) {
    if (formDirty && !force) return
    var device = root.selectedDevice
    if (!device) return
    formDirty = false
    prefixChoice = "auto"
    noDefault = false
    disableIpv6 = false
    advancedOpen = false
    profileLabel = ""
    var profile = root.shownProfile
    if (profile) {
      mode = profile.mode || "split"
      address = profile.address || ""
      gateway = profile.gateway || ""
      routes = (profile.routes || []).map(function(route) { return String(route).split(" ")[0] }).join(", ")
      dns = (profile.dns || []).join(", ")
      dnsSearch = (profile.dnsSearch || []).filter(function(domain) { return domain !== "~." }).join(" ")
      routePriority = profile.priority === "ethernet" ? "ethernet" : "wifi"
      dnsAll = profile.dnsAll === true
      profileLabel = String(profile.name || "").replace(/^splitwire\//, "")
      autoconnect = profile.autoconnect !== false
      noDefault = profile.mode === "dhcp" && profile.neverDefault === true
      return
    }
    mode = String(root.setting("defaultMode", "split"))
    routes = String(root.setting("prefillRoutes", ""))
    address = device.ipv4 && device.ipv4.length > 0 ? device.ipv4[0] : ""
    gateway = device.gateways && device.gateways.length > 0 ? device.gateways[0] : ""
    dns = (device.dns || []).join(", ")
    dnsSearch = ""
    routePriority = "wifi"
    dnsAll = true
    profileLabel = String(device.name || "")
  }

  function shortName(name) {
    return String(name || "").replace(/^splitwire\//, "")
  }

  function wifiProfileSummary(profile) {
    if (!profile) return ""
    var bits = []
    if (profile.mode === "static" && profile.address) bits.push(profile.address)
    else bits.push(strings.t("wifi.dhcpShort"))
    if (profile.hidden) bits.push(strings.t("wifi.hidden"))
    if (profile.security === "sae") bits.push("WPA3")
    else if (profile.security === "wpa-psk") bits.push("WPA2")
    else if (profile.security === "wpa-eap") bits.push("WPA-Enterprise")
    else if (profile.security === "none" || profile.security === "") bits.push(strings.t("wifi.open"))
    else bits.push(String(profile.security).toUpperCase())
    if (profile.routes && profile.routes.length > 0) bits.push(strings.t("wifi.profile.routes").arg(profile.routes.length))
    if (profile.neverDefault) bits.push(strings.t("wifi.info.neverDefaultShort"))
    if (profile.autoconnect === false) bits.push(strings.t("wifi.manual"))
    return bits.join(" · ")
  }

  function showNotice(text, isError) {
    notice = text
    noticeError = isError
    noticeTimer.restart()
  }

  function loadProfile(name) {
    if (!name || busy) return
    loadedProfileName = name
    formDirty = false
    hydrate(true)
    runCheck()
  }

  function switchProfile(name) {
    if (!name || switchingProfile !== "" || busy) return
    switchingProfile = name
    activateHelper.start([helperPath, "activate", "--name", name])
  }

  function deleteProfile(name) {
    if (!name || busy) return
    if (deletingProfile !== name) {
      deletingProfile = name
      deleteConfirmTimer.restart()
      return
    }
    deletingProfile = ""
    deletingName = name
    removeHelper.start([helperPath, "delete", name])
  }

  function refreshWifi(full, auto) {
    if (wifiScanHelper.running) {
      wifiScanQueued = true
      wifiScanQueuedFull = wifiScanQueuedFull || full === true
      return
    }
    wifiScanning = true
    wifiError = ""
    wifiScanFull = full === true
    if (wifiScanFull && auto !== true) wifiAutoRescanned = false
    var args = [helperPath, "wifi-scan"]
    if (!wifiScanFull) args.push("--cached")
    if (root.page !== "wifi") args.push("--no-profiles")
    wifiScanHelper.start(args)
  }

  function openWifiPage() {
    clearWifiSecret()
    page = "wifi"
    wifiFormOpen = false
    wifiAdvOpen = false
    wifiShowSaved = false
    wifiNotice = ""
    wifiIpNotice = ""
    flick.contentY = 0
    // Always refresh the scan when entering the Wi-Fi page; cached results are
    // shown meanwhile and the full scan updates them automatically.
    refreshWifi(true)
  }

  function clearWifiSecret() {
    wifiPassword = ""
    wifiPrivateKeyPassword = ""
    wifiPasswordRevealed = false
    wifiKeepPassword = false
  }

  function closeWifiPage() {
    clearWifiSecret()
    page = "ethernet"
    wifiFormOpen = false
    wifiAdvOpen = false
    flick.contentY = 0
  }

  function resetWifiFormOptions() {
    clearWifiSecret()
    wifiProfileLabel = ""
    wifiEditingProfile = ""
    wifiLoadedSavedName = ""
    wifiEditingIface = ""
    wifiAutoconnect = true
    wifiRoutes = ""
    wifiDnsSearch = ""
    wifiDnsAll = false
    wifiNoDefault = false
    wifiStatic = false
    wifiAddress = ""
    wifiGateway = ""
    wifiDns = ""
    wifiEap = "peap"
    wifiIdentity = ""
    wifiAnonymousIdentity = ""
    wifiPhase2Auth = "mschapv2"
    wifiCaCert = ""
    wifiDomainSuffixMatch = ""
    wifiSystemCaCerts = true
    wifiClientCert = ""
    wifiPrivateKey = ""
  }

  function pickWifiNetwork(network) {
    if (!network) return
    wifiNotice = ""
    wifiFormOpen = true
    resetWifiFormOptions()
    if (network.hidden) {
      wifiHidden = true
      wifiSsid = ""
      wifiSecurity = "wpa-psk"
      wifiPassword = ""
      return
    }
    wifiSsid = network.ssid || ""
    wifiHidden = false
    wifiSecurity = Model.wifiSecurityKey(network.security)
    wifiPassword = ""
  }

  function openHiddenWifiForm() {
    wifiNotice = ""
    wifiFormOpen = true
    resetWifiFormOptions()
    wifiHidden = true
    wifiSsid = ""
    wifiSecurity = "wpa-psk"
    wifiPassword = ""
  }

  function loadWifiProfile(profile) {
    if (!profile) return
    wifiNotice = ""
    wifiIface = profile.iface || wifiIface
    wifiSsid = profile.ssid || ""
    wifiHidden = profile.hidden === true
    wifiSecurity = profile.security === "sae" ? "sae"
      : (profile.security === "wpa-eap" ? "wpa-eap"
        : (profile.security === "none" ? "none" : "wpa-psk"))
    wifiEap = profile.eap || "peap"
    wifiIdentity = profile.identity || ""
    wifiAnonymousIdentity = profile.anonymousIdentity || ""
    wifiPhase2Auth = profile.phase2Auth || "mschapv2"
    wifiCaCert = profile.caCert || ""
    wifiDomainSuffixMatch = profile.domainSuffixMatch || ""
    wifiSystemCaCerts = profile.systemCaCerts !== false
    wifiClientCert = profile.clientCert || ""
    wifiPrivateKey = profile.privateKey || ""
    var savedPassword = String(profile.password || "")
    wifiPassword = savedPassword
    wifiPrivateKeyPassword = String(profile.privateKeyPassword || "")
    wifiPasswordRevealed = false
    wifiKeepPassword = savedPassword === "" && wifiSecurity !== "none"
    wifiStatic = profile.mode === "static"
    wifiAddress = profile.address || ""
    wifiGateway = profile.gateway || ""
    wifiDns = (profile.dns || []).join(", ")
    wifiDnsSearch = (profile.dnsSearch || []).filter(function(domain) { return domain !== "~." }).join(" ")
    wifiDnsAll = profile.dnsAll === true
    wifiRoutes = (profile.routes || []).join(", ")
    wifiNoDefault = profile.neverDefault === true
    wifiAutoconnect = profile.autoconnect !== false
    wifiEditingProfile = profile.managed === false ? String(profile.name || "") : ""
    wifiProfileLabel = profile.managed === false ? "" : root.shortName(profile.name || "")
    wifiLoadedSavedName = String(profile.name || "")
    wifiEditingIface = String(profile.iface || "")
    wifiFormOpen = true
    wifiAdvOpen = false
    flick.contentY = 0
  }

  function openWifiSettings(profile) {
    if (!profile || !profile.name || wifiSettingsLoading !== "" || wifiBusy || wifiIpBusy || wifiFormOpen) return
    wifiSettingsLoading = profile.name
    wifiProfileHelper.start([helperPath, "wifi-profile", "--name", profile.name])
  }

  function revertWifi() {
    if (!wifiRollback.available || wifiRevertBusy || busy) return
    wifiRevertBusy = true
    wifiNotice = ""
    wifiIpNotice = ""
    if (!wifiRevertHelper.start([helperPath, "wifi-revert"])) wifiRevertBusy = false
  }

  function closeWifiForm() {
    clearWifiSecret()
    wifiFormOpen = false
    wifiNotice = ""
    flick.contentY = 0
  }

  function toggleWifiAdvanced() {
    wifiIpNotice = ""
    wifiAdvOpen = !wifiAdvOpen
    if (!wifiAdvOpen) return
    var device = wifiSelectedDevice
    if (!device || !device.connected) return
    wifiStatic = device.method === "manual"
    wifiAddress = device.ipv4 && device.ipv4.length > 0 ? device.ipv4[0] : ""
    wifiGateway = device.gateway || ""
    wifiDns = device.dns && device.dns.length > 0 ? device.dns.join(", ") : ""
    wifiDnsSearch = (device.dnsSearch || []).filter(function(domain) { return domain !== "~." }).join(" ")
    wifiDnsAll = device.dnsAll === true
    wifiRoutes = (device.routes || []).join(", ")
    wifiNoDefault = device.neverDefault === true
  }

  function applyWifiIp() {
    if (!wifiConnected || wifiIpBusy) return
    wifiIpBusy = true
    wifiIpNotice = ""
    wifiIpNoticeError = false
    var args = [
      helperPath, "wifi-ip",
      "--iface", wifiIface,
      "--mode", wifiStatic ? "static" : "dhcp"
    ]
    if (wifiStatic) {
      if (wifiAddress.trim() !== "") args.push("--address", wifiAddress.trim())
      if (wifiGateway.trim() !== "") args.push("--gateway", wifiGateway.trim())
    }
    if (wifiDns.trim() !== "") {
      args.push("--dns", wifiDns.trim())
      if (wifiDnsSearch.trim() !== "") args.push("--dns-search", wifiDnsSearch.trim())
      if (wifiDnsAll) args.push("--dns-all")
    }
    if (wifiRoutes.trim() !== "") args.push("--routes", wifiRoutes.trim())
    if (wifiNoDefault) args.push("--never-default")
    var started = wifiIpHelper.start(args)
    if (!started) wifiIpBusy = false
  }

  function runWifiCommand(action, name, command) {
    if (wifiCommandHelper.running) return false
    wifiCommandHelper.action = action
    wifiCommandHelper.profileName = name
    return wifiCommandHelper.start(command)
  }

  function switchWifiProfile(name) {
    if (!name || wifiSwitchingName !== "" || wifiBusy || wifiIpBusy || wifiFormOpen) return
    wifiSwitchingName = name
    wifiNotice = ""
    if (!runWifiCommand("switch", name, [helperPath, "activate", "--name", name])) wifiSwitchingName = ""
  }

  function connectSavedWifi(profile) {
    if (!profile || !profile.name || wifiSwitchingName !== "" || wifiBusy || wifiIpBusy || wifiFormOpen) return
    wifiSwitchingName = profile.name
    wifiNotice = ""
    if (!runWifiCommand("connect", profile.name, [helperPath, "wifi-connect", "--name", profile.name])) {
      wifiSwitchingName = ""
    }
  }

  function deleteLoadedWifi() {
    var name = wifiLoadedSavedName
    if (!name || wifiBusy || wifiIpBusy || wifiCommandHelper.running) return
    if (wifiDeletingName !== name) {
      wifiDeletingName = name
      wifiDeleteConfirmTimer.restart()
      return
    }
    wifiDeletingName = ""
    wifiNotice = ""
    runWifiCommand("delete", name, [helperPath, "wifi-delete", "--name", name])
  }

  function disconnectWifi() {
    if (!wifiConnected || wifiBusy || wifiIpBusy || wifiCommandHelper.running) return
    if (!wifiConfirmDown) {
      wifiConfirmDown = true
      wifiConfirmTimer.restart()
      return
    }
    wifiConfirmDown = false
    wifiNotice = ""
    runWifiCommand("down", "", [helperPath, "down", "--iface", wifiIface])
  }

  function connectWifi() {
    if (!wifiCanConnect) return
    wifiBusy = true
    wifiNotice = ""
    wifiNoticeError = false
    var args = [
      helperPath, "wifi-apply",
      "--iface", wifiIface,
      "--ssid", wifiSsid.trim(),
      "--security", wifiSecurity,
      "--mode", wifiStatic ? "static" : "dhcp"
    ]
    if (wifiEditingProfile !== "") args.push("--profile", wifiEditingProfile)
    else if (wifiProfileLabel.trim() !== "") args.push("--name", wifiProfileLabel.trim())
    if (wifiSecurity === "wpa-eap") {
      args.push("--eap", wifiEap)
      if (wifiIdentity.trim() !== "") args.push("--identity", wifiIdentity.trim())
      if (wifiAnonymousIdentity.trim() !== "") args.push("--anonymous-identity", wifiAnonymousIdentity.trim())
      if (wifiEap !== "tls") args.push("--phase2-auth", wifiPhase2Auth)
      if (wifiCaCert.trim() !== "") args.push("--ca-cert", wifiCaCert.trim())
      if (wifiDomainSuffixMatch.trim() !== "") args.push("--domain-suffix-match", wifiDomainSuffixMatch.trim())
      if (!wifiSystemCaCerts) args.push("--no-system-ca-certs")
      if (wifiEap === "tls") {
        if (wifiClientCert.trim() !== "") args.push("--client-cert", wifiClientCert.trim())
        if (wifiPrivateKey.trim() !== "") args.push("--private-key", wifiPrivateKey.trim())
      }
    }
    if (wifiHidden) args.push("--hidden")
    if (wifiStatic) {
      if (wifiAddress.trim() !== "") args.push("--address", wifiAddress.trim())
      if (wifiGateway.trim() !== "") args.push("--gateway", wifiGateway.trim())
    }
    if (wifiDns.trim() !== "") {
      args.push("--dns", wifiDns.trim())
      if (wifiDnsSearch.trim() !== "") args.push("--dns-search", wifiDnsSearch.trim())
      if (wifiDnsAll) args.push("--dns-all")
    }
    if (wifiRoutes.trim() !== "") args.push("--routes", wifiRoutes.trim())
    if (wifiNoDefault) args.push("--never-default")
    if (!wifiAutoconnect) args.push("--no-autoconnect")
    var input = ""
    if (wifiSecurity === "wpa-eap") {
      if (wifiEap !== "tls") {
        if (wifiKeepPassword && wifiPassword === "") {
          args.push("--keep-password")
        } else {
          args.push("--password-stdin")
          input += wifiPassword + "\n"
        }
      }
      if (wifiEap === "tls" && wifiPrivateKeyPassword !== "") {
        args.push("--private-key-password-stdin")
        input += wifiPrivateKeyPassword + "\n"
      }
    } else if (wifiSecurity !== "none") {
      if (wifiKeepPassword && wifiPassword === "") {
        args.push("--keep-password")
      } else {
        args.push("--password-stdin")
        input = wifiPassword + "\n"
      }
    }
    var started = wifiApplyHelper.start(args, input)
    wifiPassword = ""
    wifiPrivateKeyPassword = ""
    if (!started) wifiBusy = false
  }

  function markEdited() {
    formDirty = true
    scheduleCheck()
  }

  function scheduleCheck() {
    if (!root.opened) return
    checkTimer.restart()
  }

  function specArgs() {
    var args = ["--iface", selectedIface, "--mode", mode]
    if (mode !== "dhcp") {
      if (address.trim() !== "") args.push("--address", address.trim())
      if (prefixChoice !== "auto" && address.indexOf("/") < 0) args.push("--prefix", String(prefixChoice))
      if (gateway.trim() !== "") args.push("--gateway", gateway.trim())
    } else if (noDefault) {
      args.push("--no-default")
    }
    if (mode === "split") {
      args.push("--priority", routePriority === "ethernet" ? "ethernet" : "wifi")
      if (routes.trim() !== "") args.push("--routes", routes.trim())
    }
    if (dns.trim() !== "") {
      args.push("--dns", dns.trim())
      if (dnsAll) args.push("--dns-all")
      if (dnsSearch.trim() !== "") args.push("--dns-search", dnsSearch.trim())
    }
    if (profileLabel.trim() !== "") args.push("--name", profileLabel.trim())
    if (!autoconnect) args.push("--no-autoconnect")
    if (disableIpv6) args.push("--ipv6", "disabled")
    return args
  }

  function parseJson(text) {
    try {
      return JSON.parse(String(text || ""))
    } catch (error) {
      return null
    }
  }

  function lastJson(text) {
    var lines = String(text || "").trim().split("\n")
    for (var i = lines.length - 1; i >= 0; i--) {
      var parsed = root.parseJson(lines[i])
      if (parsed) return parsed
    }
    return null
  }

  function runCheck() {
    if (selectedIface === "") return
    if (mode !== "dhcp" && address.trim() === "") {
      checkResult = ({ ok: false, errors: [], warnings: [], notes: [], derived: {} })
      checkReady = false
      checking = false
      return
    }
    if (checkHelper.running) return
    checking = true
    checkHelper.start([helperPath, "check"].concat(specArgs()))
  }

  function upsertStep(event) {
    var list = applySteps.slice()
    var entry = {
      index: Number(event.index),
      title: String(event.title || ""),
      detail: event.detail ? String(event.detail) : "",
      status: String(event.status || "running")
    }
    var found = -1
    for (var i = 0; i < list.length; i++) {
      if (list[i].index === entry.index) { found = i; break }
    }
    if (found >= 0) list[found] = entry
    else list.push(entry)
    list.sort(function(left, right) { return left.index - right.index })
    applySteps = list
  }

  function beginApply() {
    if (!canApply) return
    applySteps = []
    applyResult = ({})
    notice = ""
    noticeError = false
    phase = "applying"
    applyHelper.start([helperPath, "apply"].concat(specArgs()).concat(["--progress"]))
  }

  function handOffDns() {
    if (handingOffDns || busy) return
    handingOffDns = true
    handoffHelper.start([helperPath, "dns-handoff"])
  }

  function beginRestore() {
    if (!rollback.available || busy) return
    applySteps = []
    applyResult = ({})
    notice = ""
    noticeError = false
    phase = "restoring"
    revertHelper.start([helperPath, "revert", "--progress"])
  }

  function disconnectNow() {
    if (!confirmDown) {
      confirmDown = true
      confirmTimer.restart()
      return
    }
    confirmDown = false
    if (selectedIface !== "") downHelper.start([helperPath, "down", "--iface", selectedIface])
  }

  function finishPhase(ok, message) {
    if (ok) {
      phase = (phase === "restoring") ? "restored" : "done"
      notice = message
      noticeError = false
      formDirty = false
      refresh()
      checkTimer.restart()
    } else {
      phase = "error"
      notice = message
      noticeError = true
    }
  }

  // ------------------------------------------------------------- helper items

  Helper {
    id: scanHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.scanning = false
      var data = root.lastJson(stdout)
      if (!data || data.interfaces === undefined) {
        root.scanFailed = true
        root.scanError = stderr !== "" ? stderr : strings.t("error.helper")
      } else {
        root.scanFailed = false
        root.scanError = ""
        var firstLoad = Object.keys(root.snap).length === 0
        root.snap = data
        if (root.loadedProfileName !== "") {
          var stillThere = false
          for (var i = 0; i < (data.profiles || []).length; i++) {
            if (data.profiles[i].name === root.loadedProfileName) stillThere = true
          }
          if (!stillThere) root.loadedProfileName = ""
        }
        root.ensureInterface()
        if (firstLoad || !root.formDirty) root.hydrate(false)
        if (root.opened && !root.checking) root.runCheck()
        var fallback = data.fallback || {}
        if (root.opened && fallback.needed === true && fallback.ok === true) {
          root.showNotice(strings.t("notice.fallback").arg(fallback.default || ""), false)
        }
      }
      if (root.scanQueued) {
        root.scanQueued = false
        root.refresh(true)
      }
    }
  }

  Helper {
    id: checkHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.checking = false
      var data = root.lastJson(stdout)
      if (data) {
        root.checkResult = data
        root.checkReady = true
      } else {
        root.checkResult = ({ ok: false, errors: [stderr || strings.t("error.helper")], warnings: [], notes: [], derived: {} })
        root.checkReady = true
      }
    }
  }

  Helper {
    id: applyHelper
    onLine: function(line) {
      var event = root.parseJson(line)
      if (!event) return
      if (event.event === "step") root.upsertStep(event)
      else if (event.event === "done") root.applyResult = event
    }
    onFinished: function(exitCode, stdout, stderr) {
      var payload = root.applyResult && root.applyResult.event === "done" ? root.applyResult : root.lastJson(stdout)
      if (!payload) payload = ({ ok: false, errors: [stderr || strings.t("error.helper")] })
      if (payload.steps && root.applySteps.length === 0) {
        for (var i = 0; i < payload.steps.length; i++) {
          root.upsertStep({ index: i, title: payload.steps[i].title, detail: payload.steps[i].detail, status: payload.steps[i].status })
        }
      }
      if (payload.ok && payload.profile) {
        root.loadedProfileName = payload.profile
        root.formDirty = false
      }
      var errors = payload.errors || []
      var detail = errors.length > 0 ? errors.join(" · ") : (payload.ok ? strings.t("notice.applied") : strings.t("notice.failed"))
      if (payload.warnings && payload.warnings.length > 0 && payload.ok) {
        detail += " — " + payload.warnings[0]
      }
      root.finishPhase(payload.ok === true, detail)
    }
  }

  Helper {
    id: revertHelper
    onLine: function(line) {
      var event = root.parseJson(line)
      if (event && event.event === "step") root.upsertStep(event)
      else if (event && event.event === "done") root.applyResult = event
    }
    onFinished: function(exitCode, stdout, stderr) {
      var payload = root.applyResult && root.applyResult.event === "done" ? root.applyResult : root.lastJson(stdout)
      if (!payload) payload = ({ ok: false, errors: [stderr || strings.t("error.helper")] })
      if (payload.ok) root.loadedProfileName = ""
      var errors = payload.errors || []
      root.finishPhase(payload.ok === true, errors.length > 0 ? errors.join(" · ") : strings.t("notice.reverted"))
    }
  }

  Helper {
    id: activateHelper
    onFinished: function(exitCode, stdout, stderr) {
      var payload = root.lastJson(stdout)
      var name = root.switchingProfile
      root.switchingProfile = ""
      if (payload && payload.ok) {
        root.loadedProfileName = name
        root.formDirty = false
        root.hydrate(true)
        root.showNotice(
          payload.pending
            ? strings.t("notice.switchPending").arg(root.shortName(name))
            : strings.t("notice.switched").arg(root.shortName(name)),
          false
        )
        root.refresh()
      } else {
        root.showNotice(
          payload && payload.errors && payload.errors.length > 0
            ? payload.errors[0]
            : (stderr || strings.t("notice.failed")),
          true
        )
      }
    }
  }

  Helper {
    id: removeHelper
    onFinished: function(exitCode, stdout, stderr) {
      var payload = root.lastJson(stdout)
      var name = root.deletingName
      root.deletingName = ""
      if (!payload || !payload.ok) {
        root.showNotice(
          payload && payload.errors && payload.errors.length > 0
            ? payload.errors[0]
            : (stderr || strings.t("notice.failed")),
          true
        )
        return
      }
      if (root.loadedProfileName === name) root.loadedProfileName = ""
      root.formDirty = false
      root.hydrate(true)
      root.showNotice(strings.t("notice.deleted").arg(root.shortName(name)), false)
      root.refresh()
    }
  }

  Helper {
    id: handoffHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.handingOffDns = false
      var payload = root.lastJson(stdout)
      if (payload && payload.ok) {
        root.showNotice(strings.t("notice.dnsHandedOff"), false)
        root.refresh()
        root.runCheck()
      } else {
        root.showNotice(
          payload && payload.errors && payload.errors.length > 0 ? payload.errors[0] : (stderr || strings.t("notice.failed")),
          true
        )
      }
    }
  }

  Helper {
    id: downHelper
    onFinished: function(exitCode, stdout, stderr) {
      var payload = root.lastJson(stdout)
      root.notice = payload && payload.ok ? strings.t("notice.disconnected") : (stderr || strings.t("notice.failed"))
      root.noticeError = !(payload && payload.ok)
      root.refresh()
    }
  }

  Helper {
    id: wifiScanHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.wifiScanning = false
      var payload = root.lastJson(stdout)
      if (!payload || payload.devices === undefined) {
        root.wifiError = stderr !== "" ? stderr : strings.t("error.helper")
      } else {
        root.wifi = payload
        root.wifiError = payload.errors && payload.errors.length > 0 ? String(payload.errors[0]) : ""
        var list = payload.devices || []
        var exists = false
        for (var i = 0; i < list.length; i++) {
          if (list[i].name === root.wifiIface) exists = true
        }
        if (!exists) {
          var pick = ""
          for (var j = 0; j < list.length; j++) {
            if (list[j].connected) { pick = list[j].name; break }
          }
          if (pick === "" && list.length > 0) pick = list[0].name
          root.wifiIface = pick
        }
      }
      if (root.wifiScanQueued) {
        var queuedFull = root.wifiScanQueuedFull
        root.wifiScanQueued = false
        root.wifiScanQueuedFull = false
        root.refreshWifi(queuedFull)
      } else if (!root.wifiScanFull && root.wifiNetworks.length === 0 && root.wifiDevices.length > 0 && !root.wifiAutoRescanned) {
        root.wifiAutoRescanned = true
        root.refreshWifi(true, true)
      } else if (root.wifiNetworks.length > 0) {
        root.wifiAutoRescanned = false
      }
    }
  }

  Helper {
    id: wifiApplyHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.wifiBusy = false
      var payload = root.lastJson(stdout)
      if (payload && payload.ok) {
        var ssid = payload.derived && payload.derived.ssid ? payload.derived.ssid : root.wifiSsid
        root.wifiNotice = strings.t("wifi.notice.connected").arg(ssid)
        root.wifiNoticeError = false
        root.wifiFormOpen = false
        root.wifiAdvOpen = false
        root.clearWifiSecret()
        root.flick.contentY = 0
        root.refreshWifi()
        root.refresh(true)
      } else {
        root.wifiNotice = payload && payload.errors && payload.errors.length > 0
          ? String(payload.errors[0])
          : (stderr || strings.t("notice.failed"))
        root.wifiNoticeError = true
      }
    }
  }

  Helper {
    id: wifiCommandHelper
    property string action: ""
    property string profileName: ""
    onFinished: function(exitCode, stdout, stderr) {
      var action = wifiCommandHelper.action
      var name = wifiCommandHelper.profileName
      root.wifiSwitchingName = ""
      wifiCommandHelper.action = ""
      wifiCommandHelper.profileName = ""
      var payload = root.lastJson(stdout)
      if (payload && payload.ok) {
        if (action === "switch") root.wifiNotice = strings.t("notice.switched").arg(root.shortName(name))
        else if (action === "connect") root.wifiNotice = strings.t("wifi.notice.connected").arg(name)
        else if (action === "delete") {
          root.wifiNotice = strings.t("notice.deleted").arg(root.shortName(name))
          root.wifiFormOpen = false
          root.wifiEditingProfile = ""
          root.wifiLoadedSavedName = ""
          root.clearWifiSecret()
          root.flick.contentY = 0
        }
        else root.wifiNotice = strings.t("notice.disconnected")
        root.wifiNoticeError = false
        root.wifiAdvOpen = false
        root.wifiConfirmDown = false
        root.wifiIpNotice = ""
        root.refreshWifi()
        root.refresh(true)
      } else {
        root.wifiNotice = payload && payload.errors && payload.errors.length > 0
          ? String(payload.errors[0])
          : (stderr || strings.t("notice.failed"))
        root.wifiNoticeError = true
      }
    }
  }

  Helper {
    id: wifiIpHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.wifiIpBusy = false
      var payload = root.lastJson(stdout)
      if (payload && payload.ok) {
        root.wifiIpNotice = strings.t("wifi.notice.ipApplied")
        root.wifiIpNoticeError = false
        root.refreshWifi()
        root.refresh(true)
      } else {
        root.wifiIpNotice = payload && payload.errors && payload.errors.length > 0
          ? String(payload.errors[0])
          : (stderr || strings.t("notice.failed"))
        root.wifiIpNoticeError = true
      }
    }
  }

  Helper {
    id: wifiProfileHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.wifiSettingsLoading = ""
      var payload = root.lastJson(stdout)
      if (payload && payload.ok && payload.profile) root.loadWifiProfile(payload.profile)
      else {
        root.wifiNotice = payload && payload.errors && payload.errors.length > 0
          ? String(payload.errors[0])
          : (stderr || strings.t("notice.failed"))
        root.wifiNoticeError = true
      }
    }
  }

  Helper {
    id: wifiRevertHelper
    onFinished: function(exitCode, stdout, stderr) {
      root.wifiRevertBusy = false
      var payload = root.lastJson(stdout)
      if (payload && payload.ok) {
        root.wifiNotice = strings.t("wifi.notice.reverted")
        root.wifiNoticeError = false
        root.wifiAdvOpen = false
        root.wifiConfirmDown = false
        root.wifiIpNotice = ""
        root.refreshWifi()
        root.refresh(true)
      } else {
        root.wifiNotice = payload && payload.errors && payload.errors.length > 0
          ? String(payload.errors[0])
          : (stderr || strings.t("notice.failed"))
        root.wifiNoticeError = true
      }
    }
  }

  // --------------------------------------------------------------------- bar

  BarSlot {
    id: barSlot
    anchors.fill: parent
    panel: root
  }

  // ------------------------------------------------------------------ popup

  KeyboardPanel {
    id: popup
    anchorItem: barSlot
    bar: root.bar
    owner: root
    open: root.opened
    // A form needs a surface that actually owns the keyboard. KeyboardPanel
    // primes layer-shell focus on every open; the xdg popup this used to be
    // only got keys after a click had already moved focus. focusTarget is set
    // on open, not bound, because the alias is still null while the component
    // is being constructed.
    centerOnBar: false
    contentWidth: popup.fittedContentWidth(Style.space(452))
    contentHeight: popup.fittedContentHeight(flick.height)

    Flickable {
      id: flick
      width: parent.width

      // Leave room for the card's padding and never run past the screen, so a
      // short laptop screen scrolls instead of clipping the footer.
      readonly property int maxHeight: {
        var available = popup.availableCardHeight
        var cap = Style.space(820)
        if (available > 0) cap = Math.min(cap, available - popup.padding * 2 - 4)
        return Math.max(Style.space(260), cap)
      }

      // Same card height on both pages: the main form fills the cap, and the
      // Wi-Fi page matches it (scrolling only when its content runs longer).
      height: maxHeight
      contentHeight: pageHost.height
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      Keys.priority: Keys.BeforeItem
      Keys.onEscapePressed: root.close()

      Rectangle {
        parent: flick
        visible: flick.contentHeight > flick.height
        width: Style.space(3)
        radius: width / 2
        color: Util.alpha(Commons.Color.popups.text, 0.22)
        x: flick.width - width
        y: flick.visibleArea.yPosition * flick.height
        height: Math.max(Style.space(28), flick.visibleArea.heightRatio * flick.height)
      }

      Item {
        id: pageHost
        width: flick.width
        height: root.page === "wifi"
          ? Math.max(flick.height, wifiColumn.implicitHeight)
          : panelColumn.implicitHeight

        ColumnLayout {
          id: panelColumn
          width: pageHost.width
          visible: root.page === "ethernet"
          spacing: Style.spacing.md

        // ------------------------------------------------------------ header

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.md

          Text {
            textFormat: Text.PlainText
            text: "\u{F0201}"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
          }

          ColumnLayout {
            spacing: 0
            Text {
              textFormat: Text.PlainText
              text: strings.t("app.name")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: strings.t("app.tagline")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Item { Layout.fillWidth: true }

          Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: modePill.implicitWidth + Style.spacing.md * 2
            implicitHeight: Style.space(20)
            radius: height / 2
            color: Util.alpha(Commons.Color.accent, 0.12)
            border.width: 1
            border.color: Util.alpha(Commons.Color.accent, 0.32)

            Text {
              id: modePill
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: {
                var label = Model.modeLabel(root.mode)
                if (root.mode === "split") {
                  label += " · " + (root.routePriority === "ethernet" ? strings.t("priority.ethernet") : strings.t("priority.wifi"))
                }
                return label
              }
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Button {
            Layout.alignment: Qt.AlignVCenter
            text: ""
            iconText: "\u{F0450}"
            iconSpinning: root.scanning
            tooltipText: strings.t("action.refresh")
            horizontalPadding: Style.spacing.sm
            onClicked: {
              root.refresh()
              root.refreshWifi(true)
            }
          }
        }

        PanelSeparator { Layout.fillWidth: true; foreground: Commons.Color.popups.text }

        // ---------------------------------------------------------------- wi-fi

        PanelSectionHeader {
          Layout.fillWidth: true
          text: strings.t("section.wifi")
          foreground: Commons.Color.popups.text
        }

        Rectangle {
          id: wifiLauncher
          Layout.fillWidth: true
          implicitHeight: Style.space(52)
          radius: Style.cornerRadius
          color: launcherHover.hovered
            ? Util.alpha(Commons.Color.popups.text, 0.06)
            : Util.alpha(Commons.Color.accent, 0.05)
          border.width: 1
          border.color: Util.alpha(Commons.Color.accent, 0.18)

          Behavior on color { ColorAnimation { duration: Style.duration(140) } }

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.spacing.controlPaddingX
            anchors.rightMargin: Style.spacing.controlPaddingX
            spacing: Style.spacing.sm

            Rectangle {
              width: Style.space(7)
              height: width
              radius: width / 2
              color: root.wifiConnected ? Commons.Color.accent : Commons.Color.muted
              Layout.alignment: Qt.AlignVCenter
            }

            Text {
              textFormat: Text.PlainText
              text: "\u{F05A9}"
              color: root.wifiConnected ? Commons.Color.accent : Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
              spacing: 0
              Layout.fillWidth: true

              Text {
                textFormat: Text.PlainText
                text: root.wifiSelectedDevice && root.wifiSelectedDevice.connected
                  ? (root.wifiSelectedDevice.ssid || root.wifiSelectedDevice.connection || root.wifiSelectedDevice.name)
                  : strings.t("wifi.pageTitle")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                textFormat: Text.PlainText
                text: root.wifiLauncherSubtitle
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
            }

            Text {
              visible: root.wifiSelectedDevice && root.wifiSelectedDevice.ipv4 && root.wifiSelectedDevice.ipv4.length > 0
              textFormat: Text.PlainText
              text: root.wifiSelectedDevice && root.wifiSelectedDevice.ipv4 && root.wifiSelectedDevice.ipv4.length > 0
                ? root.wifiSelectedDevice.ipv4[0]
                : ""
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              Layout.alignment: Qt.AlignVCenter
            }

            Text {
              textFormat: Text.PlainText
              text: "\u{F0142}"
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              Layout.alignment: Qt.AlignVCenter
            }
          }

          HoverHandler { id: launcherHover }

          TapHandler {
            onTapped: root.openWifiPage()
          }
        }

        Rectangle {
          Layout.fillWidth: true
          visible: root.internetFallbackActive
          implicitHeight: fallbackBanner.implicitHeight + Style.spacing.sm * 2
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.warning, 0.10)
          border.width: 1
          border.color: Util.alpha(Commons.Color.warning, 0.32)

          RowLayout {
            id: fallbackBanner
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: Style.spacing.controlPaddingX
            anchors.rightMargin: Style.spacing.controlPaddingX
            anchors.topMargin: Style.spacing.sm
            anchors.bottomMargin: Style.spacing.sm
            spacing: Style.spacing.sm

            Text {
              textFormat: Text.PlainText
              text: "\u{F0026}"
              color: Commons.Color.warning
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.internetFallbackText
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }
          }
        }

        // ---------------------------------------------------- saved profiles

        PanelSectionHeader {
          Layout.fillWidth: true
          visible: root.profileList.length > 0
          text: strings.t("section.profiles")
          foreground: Commons.Color.popups.text
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xs
          visible: root.profileList.length > 0

          Repeater {
            model: root.profileList

            delegate: Rectangle {
              id: profileRow
              Layout.fillWidth: true
              implicitHeight: Style.space(40)
              radius: Style.cornerRadius

              readonly property bool isActive: modelData.name === root.activeProfileName
              readonly property bool isLoaded: modelData.name === root.loadedProfileName
              readonly property bool isDeleting: modelData.name === root.deletingProfile

              color: isLoaded
                ? Util.alpha(Commons.Color.accent, 0.10)
                : (profileHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent")
              border.width: 1
              border.color: isLoaded ? Util.alpha(Commons.Color.accent, 0.30) : "transparent"

              Behavior on color { ColorAnimation { duration: Style.duration(140) } }
              Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

              MouseArea {
                anchors.fill: parent
                onClicked: root.loadProfile(modelData.name)
              }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.spacing.controlPaddingX
                anchors.rightMargin: Style.spacing.controlPaddingX
                spacing: Style.spacing.sm

                Rectangle {
                  width: Style.space(6)
                  height: width
                  radius: width / 2
                  color: profileRow.isActive ? Commons.Color.accent : Commons.Color.muted
                  Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                  spacing: 0
                  Layout.fillWidth: true

                  Text {
                    textFormat: Text.PlainText
                    text: root.shortName(modelData.name)
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: {
                      var bits = [Model.modeLabel(modelData.mode)]
                      if (modelData.mode === "split") {
                        bits.push(modelData.priority === "ethernet" ? strings.t("priority.ethernet") : strings.t("priority.wifi"))
                      }
                      if (modelData.address) bits.push(modelData.address)
                      else if (modelData.mode === "dhcp") bits.push(strings.t("label.lease"))
                      return bits.join(" · ")
                    }
                    color: Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                  }
                }

                Text {
                  visible: profileRow.isActive
                  textFormat: Text.PlainText
                  text: strings.t("label.active")
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  Layout.alignment: Qt.AlignVCenter
                }

                Button {
                  visible: !profileRow.isActive
                  Layout.alignment: Qt.AlignVCenter
                  text: strings.t("action.switch")
                  iconText: root.switchingProfile === modelData.name ? "\u{F0772}" : "\u{F0054}"
                  iconSpinning: root.switchingProfile === modelData.name
                  horizontalPadding: Style.spacing.sm
                  verticalPadding: Style.spacing.xxs
                  bordered: true
                  foreground: Commons.Color.popups.text
                  accent: Commons.Color.accent
                  onClicked: root.switchProfile(modelData.name)
                }

                Button {
                  opacity: (profileHover.hovered || profileRow.isDeleting) ? 1 : 0
                  enabled: opacity > 0
                  Layout.alignment: Qt.AlignVCenter
                  text: ""
                  iconText: profileRow.isDeleting ? "\u{F0026}" : "\u{F01B4}"
                  tooltipText: profileRow.isDeleting ? strings.t("action.confirmDelete") : strings.t("action.delete")
                  foreground: profileRow.isDeleting ? Commons.Color.urgent : Commons.Color.muted
                  horizontalPadding: Style.spacing.sm
                  verticalPadding: Style.spacing.xxs
                  bordered: true
                  onClicked: root.deleteProfile(modelData.name)
                }
              }

              HoverHandler { id: profileHover }
            }
          }
        }

        // ------------------------------------------------------------- mode

        PanelSectionHeader {
          Layout.fillWidth: true
          text: strings.t("section.mode")
          foreground: Commons.Color.popups.text
          topPadding: Style.spacing.xs
        }

        Grid {
          id: modeGrid
          Layout.fillWidth: true
          columns: 2
          rowSpacing: Style.spacing.sm
          columnSpacing: Style.spacing.sm

          Repeater {
            model: Model.modeMeta()

            delegate: ModeCard {
              width: (modeGrid.width - modeGrid.columnSpacing) / 2
              glyph: modelData.glyph
              title: strings.t("mode." + modelData.id)
              subtitle: strings.t("modeSub." + modelData.id)
              selected: root.mode === modelData.id
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onActivated: {
                if (root.busy) return
                root.mode = modelData.id
                root.formDirty = true
                root.scheduleCheck()
              }
            }
          }
        }

        // --------------------------------------------------------- ethernet

        PanelSeparator {
          Layout.fillWidth: true
          foreground: Commons.Color.popups.text
          visible: root.phase === "idle"
        }

        // -------------------------------------------------------- interfaces

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm

          PanelSectionHeader {
            Layout.fillWidth: true
            text: strings.t("section.ethernet")
            foreground: Commons.Color.popups.text
          }

          Ipv4Ipv6Button {
            visible: root.ethernetHasIpv6
            ipv6Shown: root.showEthernetIpv6
            ipv4Tooltip: "Show IPv4 addresses"
            ipv6Tooltip: "Show IPv6 addresses"
            onToggled: root.showEthernetIpv6 = !root.showEthernetIpv6
          }
        }

        Repeater {
          model: root.interfaces

          delegate: Rectangle {
            id: ifaceRow
            readonly property string linkAddress: {
              if (root.showEthernetIpv6) {
                return modelData.ipv6Primary || (modelData.ipv6 && modelData.ipv6.length > 0 ? modelData.ipv6[0] : "")
              }
              return modelData.ipv4 && modelData.ipv4.length > 0 ? modelData.ipv4[0] : ""
            }
            Layout.fillWidth: true
            implicitHeight: Style.space(44)
            radius: Style.cornerRadius
            color: modelData.name === root.selectedIface
              ? Util.alpha(Commons.Color.accent, 0.10)
              : (ifaceHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent")
            border.width: 1
            border.color: modelData.name === root.selectedIface
              ? Util.alpha(Commons.Color.accent, 0.28)
              : "transparent"

            Behavior on color { ColorAnimation { duration: Style.duration(140) } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.controlPaddingX
              spacing: Style.spacing.md

              Rectangle {
                width: Style.space(7)
                height: width
                radius: width / 2
                color: modelData.carrier === false
                  ? Commons.Color.warning
                  : (modelData.connected ? Commons.Color.accent : Commons.Color.muted)
                Layout.alignment: Qt.AlignVCenter
                Behavior on color { ColorAnimation { duration: Style.duration(180) } }
              }

              ColumnLayout {
                spacing: 0
                Layout.fillWidth: true
                Text {
                  textFormat: Text.PlainText
                  text: modelData.name
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: {
                    var parts = []
                    parts.push(modelData.carrier === false ? strings.t("state.cable") : (modelData.connected ? strings.t("state.connected") : strings.t("state.disconnected")))
                    if (modelData.driver) parts.push(modelData.driver)
                    if (modelData.speed) parts.push(Model.formatSpeed(modelData.speed))
                    return parts.join(" · ")
                  }
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  Layout.fillWidth: true
                }
              }

              Rectangle {
                visible: modelData.usbTether === true || modelData.metered === true
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: linkBadge.implicitWidth + Style.spacing.sm * 2
                implicitHeight: Style.space(18)
                radius: height / 2
                color: Util.alpha(Commons.Color.warning, 0.12)
                border.width: 1
                border.color: Util.alpha(Commons.Color.warning, 0.32)

                Text {
                  id: linkBadge
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: {
                    var labels = []
                    if (modelData.usbTether === true) labels.push(strings.t("label.usbTether"))
                    if (modelData.metered === true) labels.push(strings.t("label.metered"))
                    return labels.join(" · ")
                  }
                  color: Commons.Color.warning
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              Text {
                Layout.maximumWidth: Style.space(170)
                textFormat: Text.PlainText
                text: ifaceRow.linkAddress !== "" ? ifaceRow.linkAddress : "—"
                color: ifaceRow.linkAddress !== "" ? Commons.Color.popups.text : Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
              }
            }

            HoverHandler { id: ifaceHover }

            TapHandler {
              onTapped: {
                if (root.busy) return
                if (root.selectedIface !== modelData.name) {
                  root.selectedIface = modelData.name
                  root.loadedProfileName = ""
                  root.formDirty = false
                  root.confirmDown = false
                  root.hydrate(true)
                  root.runCheck()
                }
              }
            }
          }
        }

        Text {
          Layout.fillWidth: true
          visible: root.interfaces.length === 0
          textFormat: Text.PlainText
          text: root.scanFailed && root.scanError !== "" ? root.scanError : strings.t("status.noInterface")
          color: root.scanFailed ? Commons.Color.urgent : Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }

        // ------------------------------------------------------------- form

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          visible: root.phase === "idle"

          Field {
            id: addressField
            Layout.fillWidth: true
            label: strings.t("label.address")
            placeholder: strings.t("placeholder.addressShort")
            value: root.address
            enabled: root.mode !== "dhcp"
            visible: root.mode !== "dhcp"
            invalid: root.needsAddress && root.address.trim() !== "" && !root.parsedAddress.ok
            hint: root.subnetHint
            foreground: Commons.Color.popups.text
            onEdited: {
              root.address = text
              root.markEdited()
            }

            Dropdown {
              Layout.preferredWidth: Style.space(76)
              Layout.maximumWidth: Style.space(76)
              Layout.alignment: Qt.AlignVCenter
              showLabel: false
              value: root.prefixChoice
              options: [
                { value: "auto", label: strings.t("prefix.auto") },
                { value: "8", label: "/8" },
                { value: "16", label: "/16" },
                { value: "24", label: "/24" },
                { value: "28", label: "/28" },
                { value: "30", label: "/30" },
                { value: "31", label: "/31" },
                { value: "32", label: "/32" }
              ]
              foreground: Commons.Color.popups.text
              onChanged: function(value) {
                root.prefixChoice = value
                root.markEdited()
              }
            }
          }

          Field {
            Layout.fillWidth: true
            label: strings.t("label.gateway")
            placeholder: strings.t("placeholder.gateway")
            value: root.gateway
            enabled: root.mode === "split" || root.mode === "internet"
            visible: root.mode !== "dhcp"
            foreground: Commons.Color.popups.text
            onEdited: {
              root.gateway = text
              root.markEdited()
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.xxs
            visible: root.mode === "split"

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.md

              Text {
                textFormat: Text.PlainText
                text: strings.t("label.priority")
                color: Qt.darker(Commons.Color.popups.text, 1.45)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                Layout.preferredWidth: Style.space(84)
                Layout.alignment: Qt.AlignVCenter
              }

              Button {
                Layout.fillWidth: true
                text: strings.t("priority.wifi")
                iconText: "\u{F05A9}"
                selected: root.routePriority === "wifi"
                bordered: true
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: {
                  root.routePriority = "wifi"
                  root.markEdited()
                }
              }

              Button {
                Layout.fillWidth: true
                text: strings.t("priority.ethernet")
                iconText: "\u{F0200}"
                selected: root.routePriority === "ethernet"
                bordered: true
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: {
                  root.routePriority = "ethernet"
                  root.markEdited()
                }
              }
            }

            Text {
              Layout.fillWidth: true
              Layout.leftMargin: Style.space(84) + Style.spacing.md
              textFormat: Text.PlainText
              text: root.priorityHint
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }
          }

          Field {
            Layout.fillWidth: true
            visible: root.mode === "split"
            label: strings.t("label.routes")
            placeholder: strings.t("placeholder.routes")
            value: root.routes
            hint: strings.t("hint.routes")
            foreground: Commons.Color.popups.text
            onEdited: {
              root.routes = text
              root.markEdited()
            }
          }

          Field {
            id: dnsField
            Layout.fillWidth: true
            label: strings.t("label.dns")
            placeholder: strings.t("placeholder.dns")
            value: root.dns
            hint: root.dnsFieldHint
            foreground: Commons.Color.popups.text
            onEdited: {
              root.dns = text
              root.markEdited()
            }
          }

          Field {
            Layout.fillWidth: true
            visible: root.dnsSet && !root.dnsAll
            label: strings.t("label.search")
            placeholder: strings.t("placeholder.search")
            value: root.dnsSearch
            foreground: Commons.Color.popups.text
            onEdited: {
              root.dnsSearch = text
              root.markEdited()
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.xxs
            visible: root.dnsSet

            Toggle {
              Layout.fillWidth: true
              label: strings.t("toggle.dnsAll")
              Layout.preferredHeight: Style.space(44)
              checked: root.dnsAll
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                root.dnsAll = !root.dnsAll
                root.markEdited()
              }
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.dnsToggleHint
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }
          }

          Rectangle {
            Layout.fillWidth: true
            visible: root.dnsProblem !== ""
            implicitHeight: dnsProblemRow.implicitHeight + Style.spacing.sm * 2
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.warning, 0.10)
            border.width: 1
            border.color: Util.alpha(Commons.Color.warning, 0.32)

            ColumnLayout {
              id: dnsProblemRow
              anchors.fill: parent
              anchors.leftMargin: Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.controlPaddingX
              anchors.topMargin: Style.spacing.sm
              anchors.bottomMargin: Style.spacing.sm
              spacing: Style.spacing.xs

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.spacing.sm

                Text {
                  textFormat: Text.PlainText
                  text: "\u{F0026}"
                  color: Commons.Color.warning
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  Layout.alignment: Qt.AlignTop
                }

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: root.dnsProblem
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.Wrap
                }
              }

              Button {
                Layout.fillWidth: true
                visible: root.dnsOverrideActive
                text: root.handingOffDns ? strings.t("action.handingOff") : strings.t("action.handOff")
                iconText: root.handingOffDns ? "\u{F0772}" : "\u{F062E}"
                iconSpinning: root.handingOffDns
                bordered: true
                enabled: !root.busy && !root.handingOffDns
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: root.handOffDns()
              }
            }
          }

          Field {
            Layout.fillWidth: true
            label: strings.t("label.profile")
            placeholder: strings.t("placeholder.profile")
            value: root.profileLabel
            hint: root.profileHint
            foreground: Commons.Color.popups.text
            onEdited: {
              root.profileLabel = text
              root.markEdited()
            }
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.md

            Toggle {
              Layout.fillWidth: true
              label: strings.t("toggle.autoconnect")
              Layout.preferredHeight: Style.space(44)
              checked: root.autoconnect
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                root.autoconnect = !root.autoconnect
                root.markEdited()
              }
            }

            Button {
              Layout.alignment: Qt.AlignVCenter
              text: strings.t("action.advanced")
              iconText: "\u{F062E}"
              foreground: Commons.Color.popups.text
              selected: root.advancedOpen
              bordered: true
              onClicked: root.advancedOpen = !root.advancedOpen
            }
          }

          Toggle {
            Layout.fillWidth: true
            visible: root.mode === "dhcp"
            label: strings.t("toggle.noDefault")
            Layout.preferredHeight: Style.space(44)
            checked: root.noDefault
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: {
              root.noDefault = !root.noDefault
              root.markEdited()
            }
          }

          Toggle {
            Layout.fillWidth: true
            visible: root.advancedOpen
            label: strings.t("toggle.ipv6")
            Layout.preferredHeight: Style.space(44)
            checked: root.disableIpv6
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: {
              root.disableIpv6 = !root.disableIpv6
              root.markEdited()
            }
          }
        }

        // ------------------------------------------------------ validation

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          visible: root.phase === "idle"

          Text {
            id: validationIcon
            textFormat: Text.PlainText
            text: root.validationGlyph
            color: root.validationColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            Layout.alignment: Qt.AlignTop
            rotation: 0

            RotationAnimator {
              target: validationIcon
              from: 0
              to: 360
              duration: 900
              loops: Animation.Infinite
              running: root.checking
              onRunningChanged: if (!running) validationIcon.rotation = 0
            }

            Behavior on color { ColorAnimation { duration: Style.duration(160) } }
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.validationLine
            color: root.validationColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
            Behavior on color { ColorAnimation { duration: Style.duration(160) } }
          }
        }

        // ---------------------------------------------------------- notice

        Rectangle {
          Layout.fillWidth: true
          visible: root.phase === "idle" && root.notice !== ""
          implicitHeight: noticeRow.implicitHeight + Style.spacing.sm * 2
          radius: Style.cornerRadius
          color: root.noticeError ? Util.alpha(Commons.Color.urgent, 0.10) : Util.alpha(Commons.Color.accent, 0.10)
          border.width: 1
          border.color: root.noticeError ? Util.alpha(Commons.Color.urgent, 0.30) : Util.alpha(Commons.Color.accent, 0.30)

          RowLayout {
            id: noticeRow
            anchors.fill: parent
            anchors.leftMargin: Style.spacing.controlPaddingX
            anchors.rightMargin: Style.spacing.controlPaddingX
            spacing: Style.spacing.sm

            Text {
              textFormat: Text.PlainText
              text: root.noticeError ? "\u{F0159}" : "\u{F012C}"
              color: root.noticeError ? Commons.Color.urgent : Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              Layout.alignment: Qt.AlignVCenter
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.notice
              color: root.noticeError ? Commons.Color.urgent : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }
          }
        }

        // ---------------------------------------------------------- actions

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          visible: root.phase === "idle"

          Button {
            Layout.fillWidth: true
            text: strings.t("action.apply")
            iconText: "\u{F012C}"
            selected: root.canApply
            bordered: true
            enabled: root.canApply
            opacity: enabled ? 1 : 0.45
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            onClicked: root.beginApply()
          }

          Button {
            text: strings.t("action.restore")
            iconText: "\u{F099B}"
            bordered: true
            visible: root.rollback.available === true
            foreground: Commons.Color.popups.text
            accent: Commons.Color.urgent
            onClicked: root.beginRestore()
          }
        }

        // -------------------------------------------------------- progress

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          visible: root.phase !== "idle"

          PanelSectionHeader {
            Layout.fillWidth: true
            text: root.phase === "applying" ? strings.t("progress.applying")
              : root.phase === "restoring" ? strings.t("progress.restoring")
              : root.phase === "done" ? strings.t("progress.applied")
              : root.phase === "restored" ? strings.t("progress.restored")
              : strings.t("progress.failed")
            foreground: Commons.Color.popups.text
          }

          Repeater {
            model: root.applySteps
            delegate: StepRow {
              Layout.fillWidth: true
              title: modelData.title
              detail: modelData.detail
              status: modelData.status
              foreground: Commons.Color.popups.text
            }
          }

          Text {
            Layout.fillWidth: true
            visible: root.notice !== ""
            textFormat: Text.PlainText
            text: root.notice
            color: root.noticeError ? Commons.Color.urgent : Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.sm

            Button {
              Layout.fillWidth: true
              text: root.phase === "error" ? strings.t("action.back") : strings.t("action.done")
              iconText: root.phase === "error" ? "\u{F0156}" : "\u{F012C}"
              selected: root.phase !== "error"
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                if (root.phase === "error") {
                  root.phase = "idle"
                  root.notice = ""
                } else {
                  root.phase = "idle"
                  root.close()
                }
              }
            }
          }
        }

        // --------------------------------------------------------- routing

        PanelSeparator { Layout.fillWidth: true; foreground: Commons.Color.popups.text }

        PanelSectionHeader {
          Layout.fillWidth: true
          text: strings.t("section.routing")
          foreground: Commons.Color.popups.text
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xs

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.sm

            Text {
              textFormat: Text.PlainText
              text: "\u{F1087}"
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              textFormat: Text.PlainText
              text: strings.t("label.defaultRoute")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              Layout.preferredWidth: Style.space(82)
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.defaultRoute
                ? root.defaultRoute.dev + (root.defaultRoute.gateway ? "  ·  " + root.defaultRoute.gateway : "")
                : strings.t("status.noDefaultRoute")
              color: root.defaultRoute ? Commons.Color.popups.text : Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Rectangle {
              visible: root.defaultRoute && root.defaultOnOther
              implicitWidth: wifiPill.implicitWidth + Style.spacing.sm * 2
              implicitHeight: Style.space(18)
              radius: height / 2
              color: Util.alpha(Commons.Color.accent, 0.12)

              Text {
                id: wifiPill
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("label.internet")
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }

          Repeater {
            model: Model.routeSummary(root.snap.routes || [], root.selectedIface)

            delegate: RowLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.sm

              Text {
                textFormat: Text.PlainText
                text: "\u{F0142}"
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                textFormat: Text.PlainText
                text: modelData.dst
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                Layout.preferredWidth: Style.space(82)
              }

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: (modelData.gateway ? modelData.gateway + "  ·  " : "") + modelData.dev
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.sm

            Text {
              textFormat: Text.PlainText
              text: "\u{F01D6}"
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              textFormat: Text.PlainText
              text: strings.t("label.dns")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              Layout.preferredWidth: Style.space(82)
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: {
                if (root.showDnsIpv6) {
                  return root.systemDnsV6.length > 0 ? root.systemDnsV6.join(", ") : strings.t("status.noDns")
                }
                if (root.systemDnsV4.length > 0) return root.systemDnsV4.join(", ")
                var link = root.selectedDevice && root.selectedDevice.dns ? root.selectedDevice.dns : []
                return link.length > 0 ? link.join(", ") : strings.t("status.noDns")
              }
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Ipv4Ipv6Button {
              visible: root.systemDnsV6.length > 0
              ipv6Shown: root.showDnsIpv6
              ipv4Tooltip: "Show IPv4 DNS"
              ipv6Tooltip: "Show IPv6 DNS"
              onToggled: root.showDnsIpv6 = !root.showDnsIpv6
            }
          }
        }

        // -------------------------------------------------------- footer

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.shownProfile ? root.shownProfile.name : strings.t("label.noProfile")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Button {
            visible: root.selectedDevice && root.selectedDevice.connected && root.selectedDevice.profile
            text: root.confirmDown ? strings.t("action.confirm") : strings.t("action.disconnect")
            iconText: "\u{F0319}"
            bordered: true
            foreground: root.confirmDown ? Commons.Color.urgent : Commons.Color.popups.text
            accent: Commons.Color.urgent
            onClicked: root.disconnectNow()
          }
        }
        }

        // ------------------------------------------------------------ wifi page

        ColumnLayout {
          id: wifiColumn
          width: pageHost.width
          height: pageHost.height
          visible: root.page === "wifi"
          spacing: Style.spacing.md

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.sm

            Button {
              text: ""
              iconText: "\u{F004D}"
              tooltipText: strings.t("wifi.back")
              horizontalPadding: Style.spacing.sm
              bordered: true
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                if (root.wifiFormOpen) root.closeWifiForm()
                else if (root.wifiAdvOpen) root.toggleWifiAdvanced()
                else root.closeWifiPage()
              }
            }

            Text {
              textFormat: Text.PlainText
              text: "\u{F05A9}"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
            }

            ColumnLayout {
              spacing: 0
              Layout.fillWidth: true

              Text {
                textFormat: Text.PlainText
                text: root.wifiFormOpen ? root.wifiFormTitle : strings.t("wifi.pageTitle")
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                textFormat: Text.PlainText
                text: root.wifiFormOpen ? strings.t("wifi.form.tagline") : strings.t("wifi.pageTagline")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
            }

            Button {
              Layout.alignment: Qt.AlignVCenter
              text: ""
              iconText: "\u{F0450}"
              iconSpinning: root.wifiScanning
              enabled: !root.wifiScanning
              tooltipText: strings.t("wifi.refresh")
              horizontalPadding: Style.spacing.sm
              onClicked: root.refreshWifi(true)
            }
          }

          PanelSeparator { Layout.fillWidth: true; foreground: Commons.Color.popups.text }

          // Connection form (visible network, hidden network, or add-hidden flow)
          ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Style.spacing.sm
            visible: root.wifiFormOpen

            Field {
              Layout.fillWidth: true
              label: strings.t("wifi.ssid")
              placeholder: strings.t("wifi.placeholder.ssid")
              value: root.wifiSsid
              hint: root.wifiHidden ? strings.t("wifi.hiddenFieldHint") : strings.t("wifi.hintPick")
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiSsid = text
                root.wifiNotice = ""
              }
            }

            Toggle {
              Layout.fillWidth: true
              label: strings.t("wifi.hidden")
              Layout.preferredHeight: Style.space(44)
              checked: root.wifiHidden
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                root.wifiHidden = !root.wifiHidden
                root.wifiNotice = ""
              }
            }

            Dropdown {
              Layout.fillWidth: true
              label: strings.t("wifi.security")
              value: root.wifiSecurity
              options: [
                { value: "wpa-psk", label: strings.t("wifi.sec.psk") },
                { value: "sae", label: strings.t("wifi.sec.sae") },
                { value: "wpa-eap", label: strings.t("wifi.sec.eap") },
                { value: "none", label: strings.t("wifi.sec.none") }
              ]
              foreground: Commons.Color.popups.text
              onChanged: function(value) {
                root.wifiSecurity = value
                if (value === "none") root.clearWifiSecret()
              }
            }

            Dropdown {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              label: strings.t("wifi.eap")
              value: root.wifiEap
              options: [
                { value: "peap", label: strings.t("wifi.eap.peap") },
                { value: "ttls", label: strings.t("wifi.eap.ttls") },
                { value: "tls", label: strings.t("wifi.eap.tls") }
              ]
              foreground: Commons.Color.popups.text
              onChanged: function(value) {
                root.wifiEap = value
                if (value === "ttls") root.wifiPhase2Auth = "mschapv2"
                root.wifiNotice = ""
              }
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              textFormat: Text.PlainText
              text: strings.t("wifi.hintEap")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              label: strings.t("wifi.identity")
              placeholder: strings.t("wifi.placeholder.identity")
              value: root.wifiIdentity
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiIdentity = text
                root.wifiNotice = ""
              }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap" && root.wifiEap !== "tls"
              label: strings.t("wifi.anonymousIdentity")
              placeholder: strings.t("wifi.placeholder.anonymousIdentity")
              value: root.wifiAnonymousIdentity
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiAnonymousIdentity = text
                root.wifiNotice = ""
              }
            }

            Dropdown {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap" && root.wifiEap !== "tls"
              label: strings.t("wifi.phase2Auth")
              value: root.wifiPhase2Auth
              options: root.wifiEap === "ttls"
                ? [
                    { value: "mschapv2", label: "MSCHAPv2" },
                    { value: "pap", label: "PAP" },
                    { value: "chap", label: "CHAP" },
                    { value: "mschap", label: "MSCHAP" }
                  ]
                : [
                    { value: "mschapv2", label: "MSCHAPv2" },
                    { value: "gtc", label: "GTC" },
                    { value: "md5", label: "MD5" },
                    { value: "tls", label: "TLS" }
                  ]
              foreground: Commons.Color.popups.text
              onChanged: function(value) { root.wifiPhase2Auth = value }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              label: strings.t("wifi.caCert")
              placeholder: strings.t("wifi.placeholder.caCert")
              hint: strings.t("wifi.hintCaCert")
              value: root.wifiCaCert
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiCaCert = text
                root.wifiNotice = ""
              }
            }

            Toggle {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              label: strings.t("wifi.systemCaCerts")
              Layout.preferredHeight: Style.space(44)
              checked: root.wifiSystemCaCerts
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.wifiSystemCaCerts = !root.wifiSystemCaCerts
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap"
              label: strings.t("wifi.domainSuffixMatch")
              placeholder: strings.t("wifi.placeholder.domainSuffixMatch")
              value: root.wifiDomainSuffixMatch
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiDomainSuffixMatch = text
                root.wifiNotice = ""
              }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap" && root.wifiEap === "tls"
              label: strings.t("wifi.clientCert")
              placeholder: strings.t("wifi.placeholder.clientCert")
              value: root.wifiClientCert
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiClientCert = text
                root.wifiNotice = ""
              }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap" && root.wifiEap === "tls"
              label: strings.t("wifi.privateKey")
              placeholder: strings.t("wifi.placeholder.privateKey")
              value: root.wifiPrivateKey
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiPrivateKey = text
                root.wifiNotice = ""
              }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity === "wpa-eap" && root.wifiEap === "tls"
              label: strings.t("wifi.privateKeyPassword")
              placeholder: strings.t("wifi.placeholder.privateKeyPassword")
              value: root.wifiPrivateKeyPassword
              masked: true
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiPrivateKeyPassword = text
                root.wifiNotice = ""
              }
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiSecurity !== "none" && !(root.wifiSecurity === "wpa-eap" && root.wifiEap === "tls")
              label: strings.t("wifi.password")
              placeholder: root.wifiSecurity === "wpa-eap" ? strings.t("wifi.placeholder.eapPassword") : strings.t("wifi.placeholder.password")
              value: root.wifiPassword
              masked: !root.wifiPasswordRevealed
              hint: root.wifiKeepPassword && root.wifiSecurity !== "none" ? strings.t("wifi.hintKeepPassword") : ""
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiPassword = text
                if (text !== "") root.wifiKeepPassword = false
                root.wifiNotice = ""
              }
            }

            Toggle {
              Layout.fillWidth: true
              visible: root.wifiSecurity !== "none" && !(root.wifiSecurity === "wpa-eap" && root.wifiEap === "tls")
              label: root.wifiPasswordRevealed ? strings.t("wifi.hidePassword") : strings.t("wifi.showPassword")
              Layout.preferredHeight: Style.space(44)
              checked: root.wifiPasswordRevealed
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.wifiPasswordRevealed = !root.wifiPasswordRevealed
            }

            WifiIpv4Fields {
              Layout.fillWidth: true
              strings: strings
              staticMode: root.wifiStatic
              address: root.wifiAddress
              gateway: root.wifiGateway
              dns: root.wifiDns
              dnsSearch: root.wifiDnsSearch
              routes: root.wifiRoutes
              dnsAll: root.wifiDnsAll
              noDefault: root.wifiNoDefault
              addressInvalid: !root.wifiParsedAddress.ok
              subnetHint: root.wifiSubnetHint
              onStaticToggled: function(value) { root.wifiStatic = value }
              onAddressEdited: function(text) { root.wifiAddress = text; root.wifiNotice = "" }
              onGatewayEdited: function(text) { root.wifiGateway = text; root.wifiNotice = "" }
              onDnsEdited: function(text) { root.wifiDns = text; root.wifiNotice = "" }
              onDnsSearchEdited: function(text) { root.wifiDnsSearch = text; root.wifiNotice = "" }
              onRoutesEdited: function(text) { root.wifiRoutes = text; root.wifiNotice = "" }
              onDnsAllToggled: function(value) { root.wifiDnsAll = value; root.wifiNotice = "" }
              onNoDefaultToggled: function(value) { root.wifiNoDefault = value; root.wifiNotice = "" }
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiLoadedSavedName !== ""
              textFormat: Text.PlainText
              text: root.wifiEditingIface !== ""
                ? root.wifiEditingIface + " · " + root.wifiLoadedSavedName
                : root.wifiLoadedSavedName
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            Field {
              Layout.fillWidth: true
              visible: root.wifiEditingProfile === ""
              label: strings.t("label.profile")
              placeholder: strings.t("placeholder.profile")
              value: root.wifiProfileLabel
              hint: root.wifiProfileHint
              foreground: Commons.Color.popups.text
              onEdited: {
                root.wifiProfileLabel = text
                root.wifiNotice = ""
              }
            }

            Toggle {
              Layout.fillWidth: true
              label: strings.t("toggle.autoconnect")
              Layout.preferredHeight: Style.space(44)
              checked: root.wifiAutoconnect
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: {
                root.wifiAutoconnect = !root.wifiAutoconnect
                root.wifiNotice = ""
              }
            }

            Button {
              Layout.fillWidth: true
              text: root.wifiBusy ? strings.t("wifi.connecting") : strings.t("wifi.connect")
              iconText: root.wifiBusy ? "\u{F0772}" : "\u{F05A9}"
              iconSpinning: root.wifiBusy
              selected: root.wifiCanConnect
              bordered: true
              enabled: root.wifiCanConnect
              opacity: enabled ? 1 : 0.45
              foreground: Commons.Color.popups.text
              accent: Commons.Color.accent
              onClicked: root.connectWifi()
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiNotice !== ""
              textFormat: Text.PlainText
              text: root.wifiNotice
              color: root.wifiNoticeError ? Commons.Color.urgent : Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Button {
              Layout.fillWidth: true
              visible: root.wifiLoadedSavedName !== ""
              text: root.wifiDeletingName === root.wifiLoadedSavedName
                ? strings.t("action.confirmDelete")
                : strings.t("action.deleteSaved")
              iconText: root.wifiDeletingName === root.wifiLoadedSavedName ? "\u{F0026}" : "\u{F01B4}"
              bordered: true
              enabled: !root.wifiBusy && !root.wifiCommandBusy
              foreground: root.wifiDeletingName === root.wifiLoadedSavedName
                ? Commons.Color.urgent
                : Commons.Color.popups.text
              accent: Commons.Color.urgent
              onClicked: root.deleteLoadedWifi()
            }

            Item { Layout.fillHeight: true }
          }

          // Wi-Fi settings: current connection, advanced IPv4, available networks
          ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Style.spacing.md
            visible: !root.wifiFormOpen

            PanelSectionHeader {
              Layout.fillWidth: true
              text: strings.t("wifi.currentConnection")
              foreground: Commons.Color.popups.text
            }

            Rectangle {
              Layout.fillWidth: true
              implicitHeight: currentCard.implicitHeight + Style.spacing.sm * 2
              radius: Style.cornerRadius
              color: root.wifiConnected
                ? Util.alpha(Commons.Color.accent, 0.08)
                : Util.alpha(Commons.Color.popups.text, 0.03)
              border.width: 1
              border.color: root.wifiConnected
                ? Util.alpha(Commons.Color.accent, 0.28)
                : Util.alpha(Commons.Color.popups.text, 0.10)

              ColumnLayout {
                id: currentCard
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: Style.spacing.controlPaddingX
                anchors.rightMargin: Style.spacing.controlPaddingX
                anchors.topMargin: Style.spacing.sm
                anchors.bottomMargin: Style.spacing.sm
                spacing: Style.spacing.sm

                RowLayout {
                  id: currentRow
                  Layout.fillWidth: true
                  spacing: Style.spacing.sm

                  Text {
                    textFormat: Text.PlainText
                    text: "\u{F05A9}"
                    color: root.wifiConnected ? Commons.Color.accent : Commons.Color.muted
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    Layout.alignment: Qt.AlignVCenter
                  }

                  ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true

                    Text {
                      Layout.fillWidth: true
                      textFormat: Text.PlainText
                      text: root.wifiStatusText
                      color: Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      wrapMode: Text.Wrap
                    }

                    Text {
                      Layout.fillWidth: true
                      visible: root.wifiDetailText !== ""
                      textFormat: Text.PlainText
                      text: root.wifiDetailText
                      color: Commons.Color.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.Wrap
                    }
                  }
                }

                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.spacing.sm
                  visible: root.wifiConnected

                  Button {
                    Layout.fillWidth: true
                    text: root.wifiAdvOpen ? strings.t("wifi.advancedHide") : strings.t("wifi.advanced")
                    iconText: "\u{F062E}"
                    selected: root.wifiAdvOpen
                    bordered: true
                    foreground: Commons.Color.popups.text
                    accent: Commons.Color.accent
                    onClicked: root.toggleWifiAdvanced()
                  }

                  Button {
                    Layout.fillWidth: true
                    text: root.wifiConfirmDown ? strings.t("action.confirm") : strings.t("action.disconnect")
                    iconText: "\u{F0319}"
                    bordered: true
                    enabled: !root.wifiCommandBusy
                    foreground: root.wifiConfirmDown ? Commons.Color.urgent : Commons.Color.popups.text
                    accent: Commons.Color.urgent
                    onClicked: root.disconnectWifi()
                  }
                }
              }
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiNotice !== ""
              textFormat: Text.PlainText
              text: root.wifiNotice
              color: root.wifiNoticeError ? Commons.Color.urgent : Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiError !== ""
              textFormat: Text.PlainText
              text: root.wifiError
              color: Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            Button {
              Layout.fillWidth: true
              visible: root.wifiRollback.available === true
              text: root.wifiRevertBusy ? strings.t("wifi.restoring") : strings.t("wifi.restorePrevious")
              iconText: root.wifiRevertBusy ? "\u{F0772}" : "\u{F099B}"
              iconSpinning: root.wifiRevertBusy
              bordered: true
              enabled: !root.wifiRevertBusy && !root.wifiBusy && !root.wifiIpBusy && !root.wifiCommandBusy
              opacity: enabled ? 1 : 0.45
              foreground: Commons.Color.popups.text
              accent: Commons.Color.urgent
              onClicked: root.revertWifi()
            }

            // Advanced IPv4 settings for the active connection
            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.sm
              visible: root.wifiAdvOpen && root.wifiConnected

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.spacing.sm

                PanelSectionHeader {
                  Layout.fillWidth: true
                  text: strings.t("wifi.advancedSection")
                  foreground: Commons.Color.accent
                }

                Ipv4Ipv6Button {
                  visible: root.wifiHasIpv6
                  ipv6Shown: root.showWifiInfoIpv6
                  ipv4Tooltip: "Show IPv4 details"
                  ipv6Tooltip: "Show IPv6 details"
                  onToggled: root.showWifiInfoIpv6 = !root.showWifiInfoIpv6
                }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: wifiInfoColumn.implicitHeight + Style.spacing.sm * 2
                radius: Style.cornerRadius
                color: Util.alpha(Commons.Color.popups.text, 0.03)
                border.width: 1
                border.color: Util.alpha(Commons.Color.popups.text, 0.10)

                ColumnLayout {
                  id: wifiInfoColumn
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  anchors.leftMargin: Style.spacing.controlPaddingX
                  anchors.rightMargin: Style.spacing.controlPaddingX
                  anchors.topMargin: Style.spacing.sm
                  anchors.bottomMargin: Style.spacing.sm
                  spacing: Style.spacing.xs

                  Repeater {
                    model: root.wifiInfoRows

                    delegate: RowLayout {
                      Layout.fillWidth: true
                      spacing: Style.spacing.sm

                      Text {
                        textFormat: Text.PlainText
                        text: modelData.label
                        color: Commons.Color.muted
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        Layout.preferredWidth: Style.space(96)
                        elide: Text.ElideRight
                      }

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: modelData.value
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.Wrap
                      }
                    }
                  }
                }
              }

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: strings.t("wifi.advancedHint").arg(
                  (root.wifiSelectedDevice && (root.wifiSelectedDevice.connection || root.wifiSelectedDevice.ssid)) || ""
                )
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                wrapMode: Text.Wrap
              }

              WifiIpv4Fields {
                Layout.fillWidth: true
                strings: strings
                staticMode: root.wifiStatic
                address: root.wifiAddress
                gateway: root.wifiGateway
                dns: root.wifiDns
                dnsSearch: root.wifiDnsSearch
                routes: root.wifiRoutes
                dnsAll: root.wifiDnsAll
                noDefault: root.wifiNoDefault
                addressInvalid: !root.wifiParsedAddress.ok
                subnetHint: root.wifiSubnetHint
                onStaticToggled: function(value) { root.wifiStatic = value }
                onAddressEdited: function(text) { root.wifiAddress = text; root.wifiIpNotice = "" }
                onGatewayEdited: function(text) { root.wifiGateway = text; root.wifiIpNotice = "" }
                onDnsEdited: function(text) { root.wifiDns = text; root.wifiIpNotice = "" }
                onDnsSearchEdited: function(text) { root.wifiDnsSearch = text; root.wifiIpNotice = "" }
                onRoutesEdited: function(text) { root.wifiRoutes = text; root.wifiIpNotice = "" }
                onDnsAllToggled: function(value) { root.wifiDnsAll = value; root.wifiIpNotice = "" }
                onNoDefaultToggled: function(value) { root.wifiNoDefault = value; root.wifiIpNotice = "" }
              }

              Button {
                Layout.fillWidth: true
                text: root.wifiIpBusy ? strings.t("wifi.applyingIp") : strings.t("wifi.applyIp")
                iconText: root.wifiIpBusy ? "\u{F0772}" : "\u{F012C}"
                iconSpinning: root.wifiIpBusy
                selected: root.wifiConnected
                bordered: true
                enabled: root.wifiConnected && !root.wifiIpBusy
                opacity: enabled ? 1 : 0.45
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: root.applyWifiIp()
              }

              Text {
                Layout.fillWidth: true
                visible: root.wifiIpNotice !== ""
                textFormat: Text.PlainText
                text: root.wifiIpNotice
                color: root.wifiIpNoticeError ? Commons.Color.urgent : Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.Wrap
              }
            }

            // Available / Saved switcher
            RowLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.sm

              PanelSectionHeader {
                Layout.fillWidth: true
                text: root.wifiShowSaved ? strings.t("wifi.savedProfiles") : strings.t("wifi.availableNetworks")
                foreground: Commons.Color.popups.text
              }

              Button {
                visible: !root.wifiShowSaved
                Layout.alignment: Qt.AlignVCenter
                text: strings.t("wifi.addHidden")
                bordered: true
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                horizontalPadding: Style.spacing.sm
                verticalPadding: Style.spacing.xxs
                onClicked: root.openHiddenWifiForm()
              }
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.xs

              Button {
                Layout.fillWidth: true
                text: strings.t("wifi.availableTab")
                selected: !root.wifiShowSaved
                bordered: true
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: root.wifiShowSaved = false
              }

              Button {
                Layout.fillWidth: true
                text: strings.t("wifi.savedTab").arg(root.wifiProfiles.length)
                selected: root.wifiShowSaved
                bordered: true
                foreground: Commons.Color.popups.text
                accent: Commons.Color.accent
                onClicked: root.wifiShowSaved = true
              }
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.spacing.sm
              visible: !root.wifiShowSaved && root.wifiDevices.length > 1

              Text {
                textFormat: Text.PlainText
                text: strings.t("wifi.device")
                color: Qt.darker(Commons.Color.popups.text, 1.45)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Dropdown {
                Layout.fillWidth: true
                showLabel: false
                value: root.wifiIface
                options: root.wifiDeviceOptions
                foreground: Commons.Color.popups.text
                onChanged: function(value) {
                  root.wifiIface = value
                  root.wifiFormOpen = false
                  root.wifiAdvOpen = false
                  root.wifiNotice = ""
                  root.wifiIpNotice = ""
                }
              }
            }

            Text {
              Layout.fillWidth: true
              visible: !root.wifiShowSaved && root.wifiScanning && root.wifiAvailableNetworks.length === 0
              textFormat: Text.PlainText
              text: strings.t("wifi.scanning")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              Layout.fillWidth: true
              visible: !root.wifiShowSaved && root.wifiSelectedDevice !== null && !root.wifiScanning && root.wifiAvailableNetworks.length === 0
              textFormat: Text.PlainText
              text: root.wifiConnected ? strings.t("wifi.noOtherNetworks") : strings.t("wifi.noNetworks")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Item {
              id: wifiListWrap
              Layout.fillWidth: true
              Layout.fillHeight: true
              Layout.minimumHeight: Style.space(126)
              implicitHeight: Math.min(
                Math.max(root.wifiAvailableNetworks.length, 1) * (Style.space(40) + Style.spacing.xs),
                Style.space(252)
              )
              visible: !root.wifiShowSaved && root.wifiAvailableNetworks.length > 0
              clip: true

              ListView {
                id: wifiList
                anchors.fill: parent
                clip: true
                spacing: Style.spacing.xs
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                model: root.wifiAvailableNetworks

                delegate: Rectangle {
                  id: wifiRow
                  width: wifiList.width
                  implicitHeight: Style.space(40)
                  radius: Style.cornerRadius

                  readonly property bool selected: modelData.hidden
                    ? (root.wifiHidden && root.wifiSsid.trim() === "")
                    : (!root.wifiHidden && modelData.ssid !== "" && root.wifiSsid === modelData.ssid)

                  color: selected
                    ? Util.alpha(Commons.Color.accent, 0.10)
                    : (wifiHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent")
                  border.width: 1
                  border.color: selected ? Util.alpha(Commons.Color.accent, 0.30) : "transparent"

                  Behavior on color { ColorAnimation { duration: Style.duration(140) } }
                  Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.spacing.controlPaddingX
                    anchors.rightMargin: Style.spacing.controlPaddingX
                    spacing: Style.spacing.sm

                    Text {
                      textFormat: Text.PlainText
                      text: Model.wifiSignalGlyph(modelData.signal)
                      color: modelData.inUse ? Commons.Color.accent : Commons.Color.muted
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      Layout.alignment: Qt.AlignVCenter
                    }

                    ColumnLayout {
                      spacing: 0
                      Layout.fillWidth: true

                      Text {
                        textFormat: Text.PlainText
                        text: modelData.hidden ? strings.t("wifi.hiddenNetwork") : modelData.ssid
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: modelData.hidden
                          ? strings.t("wifi.hiddenHint").arg(modelData.bssid || "")
                          : (modelData.security !== "" ? modelData.security : strings.t("wifi.open")) + " · " + modelData.signal + "%"
                        color: Commons.Color.muted
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                      }
                    }

                    Text {
                      visible: modelData.inUse
                      textFormat: Text.PlainText
                      text: strings.t("label.active")
                      color: Commons.Color.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      Layout.alignment: Qt.AlignVCenter
                    }

                    Button {
                      visible: modelData.ssid !== "" && !!root.wifiProfileBySsid[modelData.ssid]
                      Layout.alignment: Qt.AlignVCenter
                      text: strings.t("action.switch")
                      bordered: true
                      foreground: Commons.Color.popups.text
                      accent: Commons.Color.accent
                      horizontalPadding: Style.spacing.sm
                      verticalPadding: Style.spacing.xxs
                      onClicked: {
                        var saved = root.wifiProfileBySsid[modelData.ssid]
                        if (!saved) return
                        if (saved.managed === false) root.connectSavedWifi(saved)
                        else root.switchWifiProfile(saved.name)
                      }
                    }
                  }

                  HoverHandler { id: wifiHover }

                  TapHandler {
                    onTapped: root.pickWifiNetwork(modelData)
                  }
                }
              }

              Rectangle {
                visible: wifiList.contentHeight > wifiList.height
                width: Style.space(3)
                radius: width / 2
                color: Util.alpha(Commons.Color.popups.text, 0.18)
                x: wifiList.width - width
                y: wifiList.visibleArea.yPosition * wifiList.height
                height: Math.max(Style.space(20), wifiList.visibleArea.heightRatio * wifiList.height)
              }
            }

            Text {
              Layout.fillWidth: true
              visible: !root.wifiShowSaved
              textFormat: Text.PlainText
              text: strings.t("wifi.hintPick")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }

            Text {
              Layout.fillWidth: true
              visible: root.wifiShowSaved && root.wifiProfiles.length === 0
              textFormat: Text.PlainText
              text: strings.t("wifi.noSavedProfiles")
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
            }

            Item {
              id: wifiSavedWrap
              Layout.fillWidth: true
              Layout.fillHeight: true
              Layout.minimumHeight: Style.space(126)
              implicitHeight: Math.min(
                Math.max(root.wifiProfiles.length, 1) * (Style.space(40) + Style.spacing.xs),
                Style.space(252)
              )
              visible: root.wifiShowSaved && root.wifiProfiles.length > 0
              clip: true

              ListView {
                id: wifiSavedList
                anchors.fill: parent
                clip: true
                spacing: Style.spacing.xs
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                model: root.wifiProfiles

                delegate: Rectangle {
                  id: wifiProfileRow
                  width: wifiSavedList.width
                  implicitHeight: Style.space(40)
                  radius: Style.cornerRadius

                  readonly property bool isActive: modelData.active === true
                  readonly property bool isManaged: modelData.managed !== false

                  color: isActive
                    ? Util.alpha(Commons.Color.accent, 0.08)
                    : (wifiProfileHover.hovered ? Util.alpha(Commons.Color.popups.text, 0.05) : "transparent")
                  border.width: 1
                  border.color: isActive ? Util.alpha(Commons.Color.accent, 0.28) : "transparent"

                  Behavior on color { ColorAnimation { duration: Style.duration(140) } }
                  Behavior on border.color { ColorAnimation { duration: Style.duration(140) } }

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.spacing.controlPaddingX
                    anchors.rightMargin: Style.spacing.controlPaddingX
                    spacing: Style.spacing.sm

                    Rectangle {
                      width: Style.space(6)
                      height: width
                      radius: width / 2
                      color: wifiProfileRow.isActive ? Commons.Color.accent : Commons.Color.muted
                      Layout.alignment: Qt.AlignVCenter
                    }

                    ColumnLayout {
                      spacing: 0
                      Layout.fillWidth: true

                      TapHandler {
                        onTapped: root.openWifiSettings(modelData)
                      }

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: modelData.ssid || root.shortName(modelData.name)
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                        elide: Text.ElideRight
                      }

                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: root.wifiProfileSummary(modelData)
                        color: Commons.Color.muted
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }

                    Text {
                      visible: wifiProfileRow.isActive
                      textFormat: Text.PlainText
                      text: strings.t("label.active")
                      color: Commons.Color.accent
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      Layout.alignment: Qt.AlignVCenter
                    }

                    Button {
                      Layout.alignment: Qt.AlignVCenter
                      text: ""
                      iconText: root.wifiSettingsLoading === modelData.name ? "\u{F0772}" : "\u{F0493}"
                      iconSpinning: root.wifiSettingsLoading === modelData.name
                      tooltipText: strings.t("action.settings")
                      enabled: root.wifiSettingsLoading === "" && !root.wifiBusy && !root.wifiCommandBusy
                      horizontalPadding: Style.spacing.sm
                      verticalPadding: Style.spacing.xxs
                      bordered: true
                      foreground: Commons.Color.popups.text
                      accent: Commons.Color.accent
                      onClicked: root.openWifiSettings(modelData)
                    }
                  }

                  HoverHandler { id: wifiProfileHover }
                }
              }

              Rectangle {
                visible: wifiSavedList.contentHeight > wifiSavedList.height
                width: Style.space(3)
                radius: width / 2
                color: Util.alpha(Commons.Color.popups.text, 0.18)
                x: wifiSavedList.width - width
                y: wifiSavedList.visibleArea.yPosition * wifiSavedList.height
                height: Math.max(Style.space(20), wifiSavedList.visibleArea.heightRatio * wifiSavedList.height)
              }
            }

            Item {
              Layout.fillHeight: true
              visible: (root.wifiShowSaved && root.wifiProfiles.length === 0) || (!root.wifiShowSaved && root.wifiAvailableNetworks.length === 0)
            }
          }
        }
      }
    }
  }
}
