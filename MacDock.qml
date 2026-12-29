import QtQuick
import Quickshell
import Quickshell.Io

// Gives the dock what Omarchy hands its own dock but not a copy of it: the dock
// settings in shell.json, and a library to find and launch apps with.
Item {
  id: root

  property var shell: null
  property var manifest: null

  function closeApps() { dock.closeApps() }
  function openApps() { dock.openApps() }
  function refresh() { dock.refresh() }

  function parsed(text, previous) {
    try {
      return JSON.parse(text) || previous
    } catch (error) {
      // Read while it was being written: the next change brings the rest.
      return previous
    }
  }

  QtObject {
    id: host

    property var shellConfig: ({})
    property var defaultsConfig: ({})
    readonly property var appLibrary: library
    readonly property var bar: root.shell ? root.shell.bar : null

    function hide(id) { return root.shell ? root.shell.hide(id) : false }
    function summon(id, payload) { return root.shell ? root.shell.summon(id, payload) : false }
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"
    blockLoading: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: host.shellConfig = root.parsed(text(), host.shellConfig)
  }

  FileView {
    path: Quickshell.env("OMARCHY_PATH") + "/config/omarchy/shell.json"
    blockLoading: true
    printErrors: false
    onLoaded: host.defaultsConfig = root.parsed(text(), host.defaultsConfig)
  }

  AppLibrary {
    id: library
    shell: host
  }

  Dock {
    id: dock
    shell: host
    manifest: root.manifest
  }
}
