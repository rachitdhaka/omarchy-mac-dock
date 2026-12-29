import QtQuick
import Quickshell
import Quickshell.Io

// What this dock lets you choose beyond Omarchy's own dock settings. Kept in a
// file of its own, so Omarchy's settings stay as it wrote them.
Item {
  id: root

  // How icons answer the pointer: "wave", "single" or "none".
  readonly property string animation: ["wave", "single", "none"].indexOf(saved.animation) >= 0 ? saved.animation : "single"

  function setAnimation(name) {
    saved.animation = name
    file.writeAdapter()
  }

  FileView {
    id: file
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/mac-dock.json"
    blockLoading: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()

    JsonAdapter {
      id: saved
      property string animation: "single"
    }
  }
}
