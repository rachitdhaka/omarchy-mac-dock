import QtQuick
import QtQuick.Effects

// A Mac-style app icon: a rounded tile that holds the app's own icon, or
// whatever is placed inside it.
Item {
  id: root

  property url source
  // How the icon fits, from TileIcons.
  property var fit: null
  property color upper: "#ffffff"
  property color lower: "#e6e7eb"
  property bool pressed: false
  // The largest size it is drawn at, which the icon is loaded for.
  property real largest: width
  property real pixelRatio: 1
  default property alias content: inside.data

  readonly property bool ownTile: !!fit && fit.tile
  readonly property real iconScale: fit ? fit.scale : 0.9

  RectangularShadow {
    anchors.fill: face
    radius: face.radius
    offset.y: 1
    blur: 4
    color: Qt.rgba(0, 0, 0, 0.32)
  }

  Rectangle {
    id: face
    anchors.fill: parent
    // Apple's icon grid: a radius of 185.4 on a tile of 824.
    radius: width * 0.225
    gradient: Gradient {
      GradientStop { position: 0; color: root.ownTile ? root.fit.color : root.upper }
      GradientStop { position: 1; color: root.ownTile ? root.fit.color : root.lower }
    }
  }

  // An icon that is a tile already comes cut to this shape (tile-icons.sh)
  // and covers it; any other stands on it.
  Image {
    width: root.width * root.iconScale
    height: width
    x: (root.width - width) / 2 + (root.fit ? root.fit.dx * width : 0)
    y: (root.height - height) / 2 + (root.fit ? root.fit.dy * height : 0)
    source: root.source
    sourceSize: Qt.size(Math.ceil(root.largest * root.iconScale * root.pixelRatio * 2), Math.ceil(root.largest * root.iconScale * root.pixelRatio * 2))
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    retainWhileLoading: true
    smooth: true
    mipmap: true
  }

  Item {
    id: inside
    anchors.fill: parent
  }

  // A pressed icon darkens, as on a Mac.
  Rectangle {
    anchors.fill: parent
    radius: face.radius
    color: "#000000"
    opacity: root.pressed ? 0.35 : 0
  }
}
