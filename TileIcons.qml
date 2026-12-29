import QtQuick
import Quickshell.Io
import qs.Commons
import "DockModel.js" as DockModel

// The original icon of each app in the dock, and how it fits its tile. Each app
// is looked up once.
Item {
  id: root

  property var dock: null
  property var tiles: ({})
  property var asked: ({})
  readonly property var items: dock ? dock.items : []

  onItemsChanged: lookUp()

  function lookUp() {
    if (!root.dock || lookup.running) return
    var args = []
    for (var i = 0; i < root.items.length; i++) {
      var item = root.items[i]
      if (root.asked[item.key]) continue
      root.asked[item.key] = true
      var entry = root.dock.entryFor(item)
      args.push(item.key, DockModel.iconCandidates(entry ? entry.icon : "", item.key).join("|"))
    }
    if (args.length === 0) return
    lookup.command = [Qt.resolvedUrl("tile-icons.sh").toString().replace("file://", "")].concat(args)
    lookup.running = true
  }

  Process {
    id: lookup
    stdout: StdioCollector {
      onStreamFinished: {
        var next = Object.assign({}, root.tiles)
        text.split("\n").forEach(function(line) {
          var part = line.split("\t")
          if (part.length !== 7) return
          next[part[0]] = {
            source: part[1] ? Util.fileUrl(part[1]) : "",
            tile: part[2] === "tile",
            scale: Number(part[3]) || 0.9,
            dx: Number(part[4]) || 0,
            dy: Number(part[5]) || 0,
            color: part[6]
          }
        })
        root.tiles = next
      }
    }
    // Deferred: the process still reports running while it signals exit.
    onExited: Qt.callLater(root.lookUp)
  }
}
