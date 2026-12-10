import QtQuick
import qs.Commons
import qs.Commons as Commons

// A selectable card for one network mode. Selection is a quiet accent wash,
// not a loud fill, and the whole card raises its hand on press.
Item {
  id: root

  property string glyph: ""
  property string title: ""
  property string subtitle: ""
  property bool selected: false
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent

  signal activated()

  implicitHeight: Style.space(58)
  activeFocusOnTab: true
  focus: false

  Rectangle {
    id: surface
    anchors.fill: parent
    radius: Style.cornerRadius
    color: root.selected
      ? Util.alpha(root.accent, 0.14)
      : (hover.hovered ? Util.alpha(root.foreground, 0.06) : "transparent")
    border.width: 1
    border.color: root.selected
      ? Util.alpha(root.accent, 0.62)
      : (root.activeFocus ? Util.alpha(root.foreground, 0.5) : Util.alpha(root.foreground, 0.10))

    Behavior on color { ColorAnimation { duration: Style.duration(150) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(150) } }
  }

  Row {
    anchors.fill: parent
    anchors.leftMargin: Style.spacing.controlPaddingX
    anchors.rightMargin: Style.spacing.controlPaddingX
    spacing: Style.spacing.controlGap

    Text {
      textFormat: Text.PlainText
      text: root.glyph
      color: root.selected ? root.accent : Qt.darker(root.foreground, 1.35)
      font.family: Style.font.family
      font.pixelSize: Style.font.icon
      anchors.verticalCenter: parent.verticalCenter
      Behavior on color { ColorAnimation { duration: Style.duration(150) } }
    }

    Column {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - Style.font.icon - Style.spacing.controlGap

      Text {
        textFormat: Text.PlainText
        text: root.title
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }
      Text {
        textFormat: Text.PlainText
        text: root.subtitle
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width
      }
    }
  }

  HoverHandler { id: hover }

  TapHandler {
    onTapped: {
      root.forceActiveFocus()
      root.activated()
    }
  }

  Keys.onReturnPressed: root.activated()
  Keys.onEnterPressed: root.activated()
  Keys.onSpacePressed: root.activated()
}
