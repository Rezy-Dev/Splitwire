import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The bar glyph. Left click opens the panel, right click refreshes, and the
// colour says the one thing a glance needs: is the cable carrying a Splitwire
// profile, is it just a plain link, or is there no link at all.
Item {
  id: root

  property QtObject panel: null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var device: panel ? panel.selectedDevice : null
  readonly property bool active: !!(device && device.profile)
  readonly property bool linkUp: !!(device && device.carrier !== false)
  readonly property bool failure: panel ? panel.scanFailed : false

  readonly property color tint: {
    if (failure) return Commons.Color.urgent
    if (!device) return Qt.darker(panel && panel.bar ? panel.bar.barForeground : Commons.Color.foreground, 1.7)
    if (!linkUp) return Qt.darker(panel.bar ? panel.bar.barForeground : Commons.Color.foreground, 1.7)
    if (active) return Commons.Color.accent
    return panel && panel.bar ? panel.bar.barForeground : Commons.Color.foreground
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.panel ? root.panel.bar : null
    text: root.panel ? root.panel.barGlyph + (root.panel.barLabel ? "  " + root.panel.barLabel : "") : "\u{F0200}"
    foreground: root.tint
    activeColor: Commons.Color.accent
    active: root.panel ? root.panel.opened : false
    dimmed: root.panel ? (!root.linkUp || root.failure) : false
    tooltipText: root.panel ? root.panel.tooltipText : "Splitwire"

    onPressed: function(mouseButton) {
      if (!root.panel) return
      if (mouseButton === Qt.RightButton) root.panel.refresh()
      else root.panel.toggle()
    }
  }
}
