import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Shared IPv4 / DNS / routing fields for the Wi-Fi connect form and the
// connected Wi-Fi Advanced settings form.
ColumnLayout {
  id: root

  property var strings: null
  property bool staticMode: false
  property string address: ""
  property string gateway: ""
  property string dns: ""
  property string dnsSearch: ""
  property string routes: ""
  property bool dnsAll: false
  property bool noDefault: false
  property bool addressInvalid: false
  property string subnetHint: ""

  signal staticToggled(bool value)
  signal addressEdited(string text)
  signal gatewayEdited(string text)
  signal dnsEdited(string text)
  signal dnsSearchEdited(string text)
  signal routesEdited(string text)
  signal dnsAllToggled(bool value)
  signal noDefaultToggled(bool value)

  spacing: Style.spacing.sm

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.md

    Text {
      textFormat: Text.PlainText
      text: root.strings ? root.strings.t("wifi.addressing") : ""
      color: Qt.darker(Commons.Color.popups.text, 1.45)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      Layout.preferredWidth: Style.space(84)
      Layout.alignment: Qt.AlignVCenter
    }

    Button {
      Layout.fillWidth: true
      text: root.strings ? root.strings.t("wifi.dhcp") : ""
      selected: !root.staticMode
      bordered: true
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.staticToggled(false)
    }

    Button {
      Layout.fillWidth: true
      text: root.strings ? root.strings.t("wifi.static") : ""
      selected: root.staticMode
      bordered: true
      foreground: Commons.Color.popups.text
      accent: Commons.Color.accent
      onClicked: root.staticToggled(true)
    }
  }

  Field {
    Layout.fillWidth: true
    visible: root.staticMode
    label: root.strings ? root.strings.t("label.address") : ""
    placeholder: root.strings ? root.strings.t("placeholder.addressShort") : ""
    value: root.address
    invalid: root.address.trim() !== "" && root.addressInvalid
    hint: root.subnetHint
    foreground: Commons.Color.popups.text
    onEdited: root.addressEdited(text)
  }

  Field {
    Layout.fillWidth: true
    visible: root.staticMode
    label: root.strings ? root.strings.t("label.gateway") : ""
    placeholder: root.strings ? root.strings.t("placeholder.gateway") : ""
    value: root.gateway
    foreground: Commons.Color.popups.text
    onEdited: root.gatewayEdited(text)
  }

  Field {
    Layout.fillWidth: true
    visible: root.staticMode
    label: root.strings ? root.strings.t("label.dns") : ""
    placeholder: root.strings ? root.strings.t("placeholder.dns") : ""
    value: root.dns
    foreground: Commons.Color.popups.text
    onEdited: root.dnsEdited(text)
  }

  Field {
    Layout.fillWidth: true
    visible: root.dns.trim() !== "" && !root.dnsAll
    label: root.strings ? root.strings.t("label.search") : ""
    placeholder: root.strings ? root.strings.t("placeholder.search") : ""
    value: root.dnsSearch
    foreground: Commons.Color.popups.text
    onEdited: root.dnsSearchEdited(text)
  }

  Toggle {
    Layout.fillWidth: true
    visible: root.dns.trim() !== ""
    label: root.strings ? root.strings.t("toggle.dnsAll") : ""
    Layout.preferredHeight: Style.space(44)
    checked: root.dnsAll
    foreground: Commons.Color.popups.text
    accent: Commons.Color.accent
    onClicked: root.dnsAllToggled(!root.dnsAll)
  }

  Field {
    Layout.fillWidth: true
    label: root.strings ? root.strings.t("label.routes") : ""
    placeholder: root.strings ? root.strings.t("placeholder.routes") : ""
    value: root.routes
    hint: root.strings ? root.strings.t("wifi.hintRoutes") : ""
    foreground: Commons.Color.popups.text
    onEdited: root.routesEdited(text)
  }

  Toggle {
    Layout.fillWidth: true
    label: root.strings ? root.strings.t("wifi.toggle.noDefault") : ""
    Layout.preferredHeight: Style.space(44)
    checked: root.noDefault
    foreground: Commons.Color.popups.text
    accent: Commons.Color.accent
    onClicked: root.noDefaultToggled(!root.noDefault)
  }

  Text {
    Layout.fillWidth: true
    visible: root.staticMode
    textFormat: Text.PlainText
    text: root.strings ? root.strings.t("wifi.hintStatic") : ""
    color: Commons.Color.muted
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    wrapMode: Text.Wrap
  }
}
