import QtQuick
import qs.Commons
import qs.Commons as Commons

// PopupMenuRow drawn as a Mac menu's row: the tick comes first, and the row
// under the pointer is filled with the accent color.
Rectangle {
  id: row

  property string text: ""
  property bool checked: false
  property bool highlighted: false
  property bool submenu: false
  property bool submenuBefore: Commons.I18n.rightToLeft
  property color ink: "white"
  property color fill: "#0a84ff"
  readonly property bool hovered: rowMouse.containsMouse
  readonly property bool lit: hovered || highlighted
  readonly property int markRoom: Style.space(20)
  readonly property real contentWidth: label.implicitWidth + markRoom * 2
  signal triggered()

  width: parent ? parent.width : 0
  height: visible ? Style.space(24) : 0
  radius: Style.space(6)
  color: lit ? fill : "transparent"

  Text {
    visible: row.checked
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: Style.space(5)
    textFormat: Text.PlainText
    text: "✓"
    color: label.color
    font: label.font
  }

  Text {
    id: label
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: row.markRoom
    textFormat: Text.PlainText
    text: row.text
    color: row.lit ? "white" : row.ink
    font.family: "Inter Variable"
    font.pixelSize: Style.space(13)
  }

  Text {
    visible: row.submenu
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    textFormat: Text.PlainText
    text: row.submenuBefore ? "‹" : "›"
    color: label.color
    font.family: label.font.family
    font.pixelSize: Style.space(15)
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    onClicked: row.triggered()
  }
}
