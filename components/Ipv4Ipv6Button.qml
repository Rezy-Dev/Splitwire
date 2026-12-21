import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Compact toggle used by IPv4-only detail rows: shows "IPv6" in IPv4 mode,
// "IPv4" when IPv6 values are being displayed.
Button {
  id: root

  property bool ipv6Shown: false
  property string ipv4Tooltip: "Show IPv4 details"
  property string ipv6Tooltip: "Show IPv6 details"

  signal toggled()

  text: ipv6Shown ? "IPv4" : "IPv6"
  tooltipText: ipv6Shown ? ipv4Tooltip : ipv6Tooltip
  selected: ipv6Shown
  horizontalPadding: Style.spacing.sm
  verticalPadding: Style.spacing.xxs
  bordered: true
  foreground: Commons.Color.popups.text
  accent: Commons.Color.accent
  onClicked: root.toggled()
}
