import QtQuick
import qs.Commons
import qs.Commons as Commons

// One line in the apply progress list. The glyph is the only thing that
// changes shape; the row never reflows, so steps arriving one by one read as
// a list filling in rather than a layout jumping around.
Item {
  id: root

  property string title: ""
  property string detail: ""
  property string status: "pending" // pending | running | ok | warn | error
  property color foreground: Commons.Color.popups.text

  implicitHeight: Math.max(indicator.height, textColumn.implicitHeight)
  opacity: 0
  Component.onCompleted: entrance.start()

  readonly property string glyph: {
    if (status === "ok") return "\u{F012C}"       // md-check
    if (status === "warn") return "\u{F0026}"     // md-alert
    if (status === "error") return "\u{F0159}"    // md-close-circle
    return "\u{F0772}"                            // md-loading
  }

  readonly property color tint: {
    if (status === "ok") return Commons.Color.accent
    if (status === "warn") return Commons.Color.warning
    if (status === "error") return Commons.Color.urgent
    return Commons.Color.muted
  }

  SequentialAnimation {
    id: entrance
    NumberAnimation { target: root; property: "opacity"; to: 1; duration: Style.duration(140); easing.type: Easing.OutCubic }
  }

  Text {
    id: indicator
    textFormat: Text.PlainText
    text: root.glyph
    color: root.tint
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    anchors.top: parent.top

    Behavior on color { ColorAnimation { duration: Style.duration(160) } }

    RotationAnimator on rotation {
      from: 0
      to: 360
      duration: 900
      loops: Animation.Infinite
      running: root.status === "running" || root.status === "pending"
    }
  }

  Column {
    id: textColumn
    anchors.left: indicator.right
    anchors.leftMargin: Style.spacing.md
    anchors.right: parent.right
    spacing: 1

    Text {
      textFormat: Text.PlainText
      text: root.title
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
      width: parent.width
    }

    Text {
      textFormat: Text.PlainText
      visible: root.detail !== ""
      text: root.detail
      color: Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
      width: parent.width
    }
  }
}
