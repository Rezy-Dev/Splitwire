import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One labelled input row: a quiet label on the left, the field filling the
// rest, and an optional hint underneath that turns urgent when the helper
// rejects the value.
//
// `value` is the model. A Binding rather than a plain `text:` binding is what
// lets the user type (which writes input.text directly) without breaking the
// link, so switching interfaces can still repopulate the field afterwards.
Item {
  id: root

  property string label: ""
  property string placeholder: ""
  property string value: ""
  property alias text: input.text
  property alias input: input
  property string hint: ""
  property bool invalid: false
  property bool enabled: true
  property bool masked: false
  property int labelWidth: Style.space(84)
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent

  signal edited()

  default property alias trailingItems: trailingRow.data

  implicitHeight: layout.implicitHeight + (hintText.visible ? hintText.implicitHeight + Style.spacing.xxs : 0)
  opacity: enabled ? 1 : 0.55
  Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }

  // Sync the model into the field only when the value really differs. Typing
  // updates the model from onTextEdited with the same string, so this never
  // steals the caret and the text cannot come out backwards.
  onValueChanged: {
    if (input.text === value) return
    input.text = value
    input.cursorPosition = input.text.length
  }

  RowLayout {
    id: layout
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: Style.spacing.md

    Text {
      textFormat: Text.PlainText
      text: root.label
      color: root.invalid ? root.urgent : Qt.darker(root.foreground, 1.45)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      Layout.preferredWidth: root.labelWidth
      Layout.alignment: Qt.AlignVCenter
      elide: Text.ElideRight
      Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    }

    TextField {
      id: input
      Layout.fillWidth: true
      activeFocusOnTab: true
      Layout.preferredHeight: Style.spacing.controlHeight
      enabled: root.enabled
      placeholderText: root.placeholder
      password: root.masked
      foreground: root.foreground
      accent: root.accent
      font.pixelSize: Style.font.body
      onTextEdited: root.edited()
      onAccepted: root.edited()
    }

    RowLayout {
      id: trailingRow
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.spacing.xs
    }
  }

  Text {
    id: hintText
    visible: root.hint !== ""
    anchors.top: layout.bottom
    anchors.left: layout.left
    anchors.right: layout.right
    anchors.leftMargin: root.labelWidth + Style.spacing.md
    textFormat: Text.PlainText
    text: root.hint
    color: root.invalid ? root.urgent : Commons.Color.muted
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    wrapMode: Text.Wrap
    topPadding: Style.spacing.xxs
    Behavior on color { ColorAnimation { duration: Style.duration(140) } }
  }
}
