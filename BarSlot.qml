import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The bar glyph. Left click opens the panel, right click refreshes. The mark
// stays a lifted white on every theme so it reads at a glance; state is
// carried by the connected/disconnected glyph and the tooltip.
Item {
  id: root

  property QtObject panel: null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property bool failure: panel ? panel.scanFailed : false
  readonly property color bright: Qt.lighter(panel && panel.bar ? panel.bar.barForeground : Commons.Color.foreground, 1.55)
  readonly property color tint: failure ? Commons.Color.urgent : bright

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.panel ? root.panel.bar : null
    text: root.panel ? root.panel.barGlyph + (root.panel.barLabel ? "  " + root.panel.barLabel : "") : "\u{F0200}"
    foreground: root.tint
    activeColor: root.tint
    active: root.panel ? root.panel.opened : false
    dimmed: false
    tooltipText: root.panel ? root.panel.tooltipText : "Splitwire"

    onPressed: function(mouseButton) {
      if (!root.panel) return
      if (mouseButton === Qt.RightButton) root.panel.refresh()
      else root.panel.toggle()
    }
  }
}
