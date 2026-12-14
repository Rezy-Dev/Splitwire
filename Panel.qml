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
      root.refresh()
      focusTimer.restart()
    }
    confirmDown = false
  }

  Timer {
    id: pollTimer
    interval: Math.max(3, Number(root.setting("pollSeconds", 8))) * 1000
    running: Number(root.setting("pollSeconds", 8)) > 0
    repeat: true
    onTriggered: if (!root.busy) root.refresh(true)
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

  // ------------------------------------------------------------------ helper

  function refresh(silent) {
    if (scanHelper.running) {
      scanQueued = true
      return
    }
    scanning = !silent
    scanHelper.start([helperPath, "snapshot", "--light", "--heal"])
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

      height: Math.min(panelColumn.implicitHeight, maxHeight)
      contentHeight: panelColumn.implicitHeight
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

      ColumnLayout {
        id: panelColumn
        width: flick.width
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
            onClicked: root.refresh()
          }
        }

        PanelSeparator { Layout.fillWidth: true; foreground: Commons.Color.popups.text }

        // -------------------------------------------------------- interfaces

        PanelSectionHeader {
          Layout.fillWidth: true
          text: strings.t("section.ethernet")
          foreground: Commons.Color.popups.text
        }

        Repeater {
          model: root.interfaces

          delegate: Rectangle {
            id: ifaceRow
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

              Text {
                textFormat: Text.PlainText
                text: modelData.ipv4 && modelData.ipv4.length > 0 ? modelData.ipv4[0] : "—"
                color: modelData.ipv4 && modelData.ipv4.length > 0 ? Commons.Color.popups.text : Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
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

        // ------------------------------------------------------------- form

        PanelSeparator {
          Layout.fillWidth: true
          foreground: Commons.Color.popups.text
          visible: root.phase === "idle"
        }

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
            textFormat: Text.PlainText
            text: root.validationGlyph
            color: root.validationColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            Layout.alignment: Qt.AlignTop

            RotationAnimator on rotation {
              from: 0
              to: 360
              duration: 900
              loops: Animation.Infinite
              running: root.checking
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
                var link = root.selectedDevice && root.selectedDevice.dns ? root.selectedDevice.dns : []
                var system = root.snap.dns && root.snap.dns.servers ? root.snap.dns.servers : []
                if (link.length > 0) return link.join(", ")
                return system.length > 0 ? system.join(", ") : strings.t("status.noDns")
              }
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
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
    }
  }
}
