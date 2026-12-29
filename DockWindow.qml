import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DockModel.js" as DockModel

// One screen's dock. Mapped only while this screen is on a workspace that has
// one, so a session with the tiled dock turned off holds no live layer surface
// and dmabuf swapchain on its tiled workspaces. Under a fullscreen window it
// stays mapped and as it was, since the compositor keeps it out of sight:
// mapping it again would bring the dock in several frames late on the way
// back to a workspace that shows it.
PanelWindow {
  id: window
  visible: window.present
  // Right-to-left languages read this window mirrored.
  Binding { target: window.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
  Binding { target: window.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }


  property var dock: null

  readonly property string position: dock ? dock.position : "bottom"
  readonly property bool vertical: dock ? dock.vertical : false
  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var workspace: monitor ? monitor.activeWorkspace : null
  readonly property int workspaceId: workspace ? workspace.id : -1
  // The most fullscreen window on the workspace, as Hyprland counts it: 1 is
  // maximized, and 2 or 3 fullscreen.
  readonly property int fullscreenMode: currentFullscreenMode()

  function currentFullscreenMode() {
    var mode = 0
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
      var ipc = toplevel.lastIpcObject
      mode = Math.max(mode, ipc && ipc.fullscreen ? ipc.fullscreen : 0)
    }
    return mode
  }

  // Whether a fullscreen window is over the dock, worked out afresh: asked in
  // the middle of a switch of workspace, the properties above may not have
  // caught up with it yet.
  function covered() {
    return currentFullscreenMode() >= 2
  }
  readonly property bool floating: !!dock && dock.isFloating(workspaceId)
  // Whether the workspace has a window on it. One minimized to the dock waits
  // on a workspace of its own, so it does not count.
  readonly property bool occupied: {
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (toplevels[i].workspace && toplevels[i].workspace.id === workspaceId) return true
    }
    return false
  }
  // The Mac's Dock always stands on its glass, so auto does too here.
  readonly property bool glassy: !!dock && dock.background !== "none"
  readonly property bool present: !!dock && dock.visibility !== "off" && (floating || !!workspace)
  readonly property bool shown: present && fullscreenMode < 2
  // A hidden dock waits off screen until the pointer reaches its edge, and
  // stays while the pointer, a menu, or a drag still needs it. As it comes, the
  // dock stays out on an empty workspace, where it is the way to start
  // something, and hides once the workspace has a window. It can also be set to
  // stay out always or to hide always. A maximized window hides it either way,
  // so it can still be called up.
  readonly property bool autohide: !!dock && (dock.visibility === "hidden" || fullscreenMode === 1 || (dock.visibility === "first-app" && occupied))
  property bool revealed: false
  readonly property bool menuOpen: menuItem !== null || settingsMenu
  readonly property bool tucked: autohide && !(revealed || menuOpen || dragging || movingDock || holdOpen || insertIndex >= 0)
  readonly property bool contentShown: shown && !tucked

  readonly property int gap: Style.spacing.xs

  // The Mac's Dock's proportions, a fifth larger than its default size, on
  // whole device pixels.
  function snap(value) {
    return Math.round(value * Style.fontScale * devicePixelRatio) / devicePixelRatio
  }
  readonly property real tileSize: snap(46.4)
  readonly property real tileGap: snap(13.1)
  readonly property real innerInset: snap(8.3)
  readonly property real edgeInset: snap(11.9)
  readonly property real edgeGap: snap(5)
  readonly property real dividerRoom: snap(30)
  // A slot along the dock, and how deep the glass is.
  readonly property real slotSize: tileSize + tileGap
  readonly property real depth: innerInset + tileSize + edgeInset
  readonly property bool dark: Commons.Color.background.hslLightness < 0.5
  readonly property color ink: dark ? "#ffffff" : "#1d1d1f"

  // The first of the open apps that are not kept in the dock, which a line
  // sets apart, or -1.
  readonly property int dividerIndex: {
    var items = dock ? dock.items : []
    var first = -1
    for (var i = 0; i < items.length; i++) {
      if (!dock.isPinned(items[i].key)) {
        if (first < 0) first = i
      } else if (first >= 0) return -1
    }
    return first > 0 ? first : -1
  }

  function slotStart(index) {
    return (index + 1) * slotSize + (dividerIndex >= 0 && index >= dividerIndex ? dividerRoom : 0)
  }

  // How the icons answer the pointer, picked in the apps button's menu: a wave
  // that runs through the icons near it, only the icon under it, or nothing.
  DockSettings { id: settings }
  readonly property real hoverScale: settings.animation === "single" ? 1.12 : 1

  // The wave. Slots stay where they are and take the pointer; only what
  // is drawn moves. Every point of the dock is spread away from the pointer by
  // a curve that is highest under it, so the point under the pointer keeps its
  // place, and the icon there is always the one whose slot it is in.
  readonly property real zoomBy: settings.animation === "wave" ? 0.65 : 0
  readonly property real zoomReach: slotSize * 3
  readonly property real zoomRise: Math.max(0, tileSize * zoomBy - innerInset)
  readonly property bool zoomOn: contentShown && !dragging && !movingDock && insertIndex < 0 && (menuOpen || (overDock && !hoverStale))
  property real zoomAt: 0
  property real zoom: zoomOn ? 1 : 0
  Behavior on zoom { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

  function spread(along) {
    var from = along - zoomAt
    var grown = Math.abs(from) >= zoomReach ? (from < 0 ? -1 : 1) * zoomReach / 2
      : (from + zoomReach / Math.PI * Math.sin(Math.PI * from / zoomReach)) / 2
    return along + zoomBy * zoom * grown
  }

  // Whether the pointer is over the dock or an icon risen out of it.
  readonly property bool overDock: stageHover.hovered && hitZone.holds(stageHover.point.position)
  onOverDockChanged: if (!overDock && autohide) hideTimer.restart()
  // Room inward of the dock for its menus: the tallest, the apps button's,
  // has five rows.
  readonly property int popupRoom: Style.spacing.popupRowHeight * 5 + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap * 2
  // A submenu opens beside the menu, which a vertical dock needs the width for.
  // It is as wide as the widest choice any of the submenus holds, so none is
  // clipped by the window, and the window does not resize as one opens.
  readonly property int submenuRoom: Math.max(Style.space(140), Math.ceil(submenu.widestOf(false))) + Style.spacing.sm * 2 + Style.normalBorderWidth * 2 + gap
  // Icons pop away from the screen edge.
  readonly property int popOrigin: position === "top" ? Item.Top
    : position === "left" ? Item.Left
    : position === "right" ? Item.Right
    : Item.Bottom

  // The app being dragged along the dock, how far the pointer has taken it,
  // and the slot it would land in.
  property int dragIndex: -1
  property int dropIndex: -1
  property real dragOffset: 0
  readonly property bool dragging: dragIndex >= 0
  // Off while a drop resets the slots: they snap to where the reorder puts
  // them rather than sliding back from where they stepped aside. Set before
  // the drag state changes, so the slots never see the reset animated.
  property bool animateShifts: true
  // After a drop the slots have moved under a pointer that has not, so what
  // they think is hovered is stale until it moves again.
  property bool hoverStale: false
  property point dropPoint
  // Where an app dragged in from the app grid would land, or -1.
  property int insertIndex: -1
  // The apps button dragged toward another screen edge moves the dock there,
  // to any edge but the bar's.
  property bool movingDock: false
  // A dock that has just moved stays out a moment, auto-hide or not, so it is
  // seen to have arrived rather than vanishing as it lands.
  property bool holdOpen: false

  function holdOpenBriefly() {
    window.holdOpen = true
    holdTimer.restart()
  }

  // A move asked for here: by the drag or the Position menu. The saved
  // position lands a moment later, so the dock is held open from the request
  // and again from its arrival. A position that arrives unasked, as the saved
  // one does at startup, holds nothing open.
  property bool moveRequested: false

  function moveTo(edge) {
    window.moveRequested = true
    window.holdOpenBriefly()
    Util.execDetached("omarchy-dock position " + edge)
  }

  onPositionChanged: {
    if (!window.moveRequested) return
    window.moveRequested = false
    window.holdOpenBriefly()
  }

  Timer {
    id: holdTimer
    interval: 1000
    onTriggered: {
      window.holdOpen = false
      if (window.autohide) hideTimer.restart()
    }
  }

  // The edge the pointer is nearest while the dock is dragged, shown by the
  // outline that previews the move.
  function trackMove(point) {
    if (!window.dock) return
    window.dock.moveScreen = window.screen
    window.dock.moveLength = window.vertical ? body.height : body.width
    window.dock.moveThickness = window.depth
    window.dock.moveEdge = DockModel.nearestEdge(point.x, point.y, window.screen.width, window.screen.height, window.barEdge)
  }

  function endMove() {
    window.movingDock = false
    if (!window.dock) return
    window.dock.moveEdge = ""
    window.dock.moveScreen = null
  }
  // The bar's edge, which the dock keeps off. A hidden bar holds none.
  readonly property string barEdge: dock && dock.shell && dock.shell.bar && !dock.shell.bar.barHidden ? String(dock.shell.bar.position || "top") : ""

  // Where this window sits on its screen, which a point from the app grid's
  // fullscreen surface is given in: against its edge, clear of the space
  // other surfaces such as the bar reserve. Hyprland lists that space as
  // left, top, right, bottom.
  function origin() {
    var reserved = monitor && monitor.lastIpcObject && monitor.lastIpcObject.reserved ? monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    var left = reserved[0] || 0, top = reserved[1] || 0, right = reserved[2] || 0, bottom = reserved[3] || 0
    var x = window.position === "right" ? screen.width - right - window.width : left
    var y = window.position === "bottom" ? screen.height - bottom - window.height : top
    return Qt.point(x, y)
  }

  // An app from the app grid lands where the pointer is, once it is over the
  // dock or close to it on the inward side.
  function moveExternalDrag(screenX, screenY) {
    var at = window.origin()
    var point = Qt.point(screenX - at.x - body.x, screenY - at.y - body.y)
    var reach = window.slotSize
    var along = window.vertical ? point.y : point.x
    var across = window.vertical ? point.x : point.y
    var length = window.vertical ? body.height : body.width
    var depth = window.vertical ? body.width : body.height
    var near = along >= -window.slotSize && along <= length + window.slotSize && across >= -reach && across <= depth + reach
    if (window.shown && window.autohide && near) window.revealed = true
    window.insertIndex = window.shown && near ? window.slotIndexAt(point) : -1
  }

  function dropExternalDrag(screenX, screenY, key) {
    window.moveExternalDrag(screenX, screenY)
    window.settleShifts()
    if (window.insertIndex >= 0 && key && window.dock) window.dock.pinAt(key, window.insertIndex)
    window.endExternalDrag()
  }

  function endExternalDrag() {
    window.insertIndex = -1
    if (window.autohide) hideTimer.restart()
  }

  // The slot a point along the dock falls before, counting from the first app,
  // which comes after the apps button.
  function slotIndexAt(point) {
    var along = window.vertical ? point.y : point.x
    if (window.dividerIndex >= 0 && along > window.slotStart(window.dividerIndex) - window.dividerRoom / 2) along -= window.dividerRoom
    var first = window.slotSize
    var count = window.dock ? window.dock.itemModel.count : 0
    return Math.max(0, Math.min(count, Math.round((along - first) / window.slotSize)))
  }

  // A drag's distance without the divider's room, which slots do not count.
  function slotOffset(from, delta) {
    if (window.dividerIndex < 0) return delta
    var line = window.slotStart(window.dividerIndex) - window.dividerRoom / 2
    var to = window.slotStart(from) + window.slotSize / 2 + delta
    if (from < window.dividerIndex) return to > line ? Math.max(0, delta - window.dividerRoom) : delta
    return to < line ? Math.min(0, delta + window.dividerRoom) : delta
  }
  property var menuItem: null
  property Item menuSlot: null
  // The apps button's menu: where the dock sits, the layout, and when the dock
  // is out. Each opens its choices in a submenu beside it, on hover as a menu
  // bar's do, or on a click.
  property bool settingsMenu: false
  property string openSubmenu: ""
  // Whether the submenu opens on the near side of the menu, for the rows'
  // marks to point that way.
  readonly property bool submenuBefore: submenu.x < menu.x

  onWorkspaceIdChanged: if (dock) dock.readMode(workspaceId)
  onShownChanged: {
    if (shown) return
    closeMenu()
    endMove()
    window.revealed = false
  }
  Component.onCompleted: if (dock) dock.readMode(workspaceId)

  function openMenu(item, slot) {
    window.settingsMenu = false
    window.menuItem = item
    window.menuSlot = slot
  }

  function openSettingsMenu(slot) {
    window.menuItem = null
    window.openSubmenu = ""
    window.settingsMenu = true
    window.menuSlot = slot
  }

  // The layout picked here goes to the workspace the dock is on and becomes
  // the default every workspace uses, as under Appearance > Workspace Layout.
  // Other workspaces with windows on them keep the layout they have. The
  // layout commands act on the focused workspace, so a choice on another
  // screen's dock focuses that screen first. The default is saved only when
  // it changes, as saving it reloads Hyprland, and not at all for a workspace
  // that cannot take a layout, such as a named one.
  function setLayout(mode) {
    var command = "omarchy-hyprland-workspace-layout-toggle " + mode
      + " && if [[ $(omarchy-hyprland-workspace-layout-default) != \"" + mode + "\" ]]; then omarchy-hyprland-workspace-layout-default " + mode + "; fi"
    if (window.monitor && !window.monitor.focused)
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + window.monitor.name + "\" })") + " >/dev/null && { " + command + "; }"
    Util.execDetached(command)
  }

  function settleShifts() {
    window.animateShifts = false
    Qt.callLater(function() { window.animateShifts = true })
  }

  function endDrag() {
    window.settleShifts()
    window.hoverStale = true
    window.dragIndex = -1
    window.dropIndex = -1
    window.dragOffset = 0
  }

  function closeMenu() {
    window.menuItem = null
    window.settingsMenu = false
    window.openSubmenu = ""
    window.menuSlot = null
    if (window.autohide) hideTimer.restart()
  }

  // Places the menu inward of the dock, centered on a slot.
  readonly property real lift: menuOpen ? zoomRise : 0

  function popupX(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, slot.drawnCenter, 0).x
    if (window.position === "left") return body.x + body.width + window.gap + window.lift
    if (window.position === "right") return body.x - window.gap - window.lift - popup.width
    return Math.max(window.gap, Math.min(window.width - popup.width - window.gap, center - popup.width / 2))
  }

  // A submenu sits beside the menu, away from the dock, with its first row
  // level with the row that opened it, as far as the room inward of the dock
  // allows. It overlaps the menu by a border, as macOS's do, so the two share
  // one edge rather than standing a sliver apart.
  function submenuX(popup) {
    var after = menu.x + menu.width - Style.normalBorderWidth
    var before = menu.x - popup.width + Style.normalBorderWidth
    if (window.position === "left") return after
    if (window.position === "right") return before
    if (Commons.I18n.rightToLeft) return before >= window.gap ? before : after
    return after + popup.width <= window.width - window.gap ? after : before
  }

  function submenuY(row, popup) {
    if (!row) return 0
    var top = menu.y + menuColumn.y + row.y - popup.contentTopInset
    var low = window.position === "top" ? body.y + body.height + window.gap + window.lift : window.gap
    var high = window.position === "bottom" ? body.y - window.gap - window.lift - popup.height : window.height - popup.height - window.gap
    return Math.max(low, Math.min(high, top))
  }

  function popupY(slot, popup) {
    if (!slot) return 0
    var center = slot.mapToItem(window.contentItem, 0, slot.drawnCenter).y
    if (window.position === "top") return body.y + body.height + window.gap + window.lift
    if (window.position === "bottom") return body.y - window.gap - window.lift - popup.height
    return Math.max(window.gap, Math.min(window.height - popup.height - window.gap, center - popup.height / 2))
  }

  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  // Kept clear of the bar's reserved edge, without reserving one of its own:
  // floating windows go where they are put.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0

  anchors {
    top: window.position !== "bottom"
    bottom: window.position !== "top"
    left: window.position !== "right"
    right: window.position !== "left"
  }

  implicitWidth: window.vertical ? Math.ceil(window.edgeGap + window.depth + window.zoomRise + window.popupRoom + window.submenuRoom) : 0
  implicitHeight: window.vertical ? 0 : Math.ceil(window.edgeGap + window.depth + window.zoomRise + window.popupRoom)

  mask: Region {
    item: window.contentShown ? hitZone : null

    Region { item: window.shown && window.autohide ? edgeTrigger : null }
    Region { item: menu.visible ? menu : null }
    Region { item: submenu.visible ? submenu : null }
  }

  onAutohideChanged: window.revealed = false

  Timer {
    id: hideTimer
    // Long enough to cross a gap between the edge and the icons, no longer.
    interval: 150
    onTriggered: {
      if (!window.overDock && !edgeHover.hovered && !window.menuOpen && !window.dragging && !window.movingDock && !window.holdOpen) window.revealed = false
    }
  }

  HyprlandFocusGrab {
    active: window.menuOpen
    windows: [window]
    onCleared: window.closeMenu()
  }

  // The glass the icons stand on, which Hyprland blurs behind (the dock-glassy
  // toggle). It belongs to the dock, slides and dims with it, and stretches
  // with the icons as they grow.
  Rectangle {
    id: shelf

    readonly property real past: window.innerInset - window.tileGap / 2
    readonly property real from: window.spread(0) - past
    readonly property real length: window.spread(body.length) + past - from

    visible: window.glassy && window.present && body.tuck < body.tuckedBy
    opacity: body.opacity
    color: window.dark ? Qt.rgba(0.16, 0.16, 0.18, 0.42) : Qt.rgba(0.96, 0.96, 0.97, 0.45)
    border.color: window.dark ? Qt.rgba(1, 1, 1, 0.2) : Qt.rgba(1, 1, 1, 0.55)
    border.width: 1 / window.devicePixelRatio
    radius: window.snap(19.6)
    x: body.x + (window.vertical ? (window.position === "left" ? window.edgeGap : 0) : from)
    y: body.y + (window.vertical ? from : (window.position === "top" ? window.edgeGap : 0))
    width: window.vertical ? window.depth : length
    height: window.vertical ? length : window.depth
  }

  // Follows the pointer for the whole dock. It is still while a menu is open,
  // so the icon the menu belongs to stays risen.
  Item {
    id: stage
    anchors.fill: parent
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    HoverHandler {
      id: stageHover
      onPointChanged: {
        var at = Qt.point(point.position.x - body.x, point.position.y - body.y)
        if (window.overDock && !window.menuOpen) window.zoomAt = window.vertical ? at.y : at.x
        // Only a real move clears it: the release itself reports the pointer too.
        if (!window.hoverStale || window.dragging) return
        if (Math.hypot(at.x - window.dropPoint.x, at.y - window.dropPoint.y) > Style.space(4)) window.hoverStale = false
      }
    }

  // The zone that brings an auto-hidden dock back and keeps it out. Tucked, it
  // is a strip along the screen edge, running past both ends of the dock so a
  // pointer aimed at the last icon still lands in it. Out, it reaches around
  // the dock by half its depth, so a pointer straying just off the icons does
  // not send the dock away.
  Item {
    id: edgeTrigger

    readonly property int margin: Math.round((window.depth + window.edgeGap) / 2)
    readonly property int depth: window.tucked ? (window.gap + Style.spacing.xxs) * 2 : window.edgeGap + window.depth + margin
    readonly property int length: (window.vertical ? body.height : body.width) + margin * 2

    x: window.position === "left" ? 0 : window.position === "right" ? window.width - depth : body.x - margin
    y: window.position === "top" ? 0 : window.position === "bottom" ? window.height - depth : body.y - margin
    width: window.vertical ? depth : length
    height: window.vertical ? length : depth

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) window.revealed = true
        else hideTimer.restart()
      }
    }
  }

  // Where the dock takes the pointer: itself, and the icons risen out of it.
  Item {
    id: hitZone

    // Set after the fact: it decides whether the pointer is over the dock,
    // which is what it follows.
    property real rise: 0

    function settle() {
      rise = window.zoomOn ? window.zoomRise : 0
    }

    Connections {
      target: window
      function onZoomOnChanged() { Qt.callLater(hitZone.settle) }
    }

    function holds(at) {
      return at.x >= x && at.x <= x + width && at.y >= y && at.y <= y + height
    }

    x: body.x - (window.position === "right" ? rise : 0)
    y: body.y - (window.position === "bottom" ? rise : 0)
    width: body.width + (window.vertical ? rise : 0)
    height: body.height + (window.vertical ? 0 : rise)
  }

  Item {
    id: body

    // Dimmed while the dock is being dragged to another edge.
    opacity: window.movingDock ? 0.45 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    // The strip keeps its order in every language, like the bar: drags and
    // drops reckon slots along x from the first app. Only the menu mirrors.
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    readonly property real length: window.slotStart(appRepeater.count)
    readonly property real tuckedBy: window.depth + window.edgeGap + 1

    width: window.vertical ? window.depth + window.edgeGap : length
    height: window.vertical ? length : window.depth + window.edgeGap
    // How far the dock is tucked past its edge. Auto-hide slides it, but only
    // on the workspace it was already out on: a dock that was not shown, or
    // one arriving with a switch of workspace, is where it belongs at once.
    // Switching happens all day, and a dock sliding off as the windows come
    // in says nothing about where either went.
    readonly property real tuckTarget: window.tucked ? tuckedBy : 0
    property real tuck: 0
    // The workspace the dock has been placed on. It follows a switch only
    // once everything the switch changes has settled, so whatever comes of
    // the switch finds the two apart, in whichever order the bindings update.
    property int tuckWorkspace: -1

    // Under a fullscreen window the dock is out of sight and stays where it
    // was on the workspace before. The compositor brings a layer it hid back
    // as last drawn, some frames before the shell can draw it again, and the
    // workspace gone back to is most often the one just left: tucked here, the
    // wallpaper would stand without its dock for those frames.
    function placeTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      if (window.present && tuckWorkspace === window.workspaceId) {
        tuckMotion.to = tuckTarget
        tuckMotion.start()
      } else {
        tuck = tuckTarget
      }
    }

    function catchUpTuck() {
      if (window.covered()) return
      tuckMotion.stop()
      tuck = tuckTarget
    }

    function settleWorkspace() {
      tuckWorkspace = window.workspaceId
    }

    onTuckTargetChanged: placeTuck()
    Component.onCompleted: {
      settleWorkspace()
      tuck = tuckTarget
    }

    Connections {
      target: window
      function onWorkspaceIdChanged() { Qt.callLater(body.settleWorkspace) }
      function onShownChanged() { body.catchUpTuck() }
    }

    // Tucking away is quicker than coming back, though not so quick that the
    // dock seems to vanish rather than slide off. A gentler curve than
    // Style.easeOut, which crosses the short slide in a frame or two.
    NumberAnimation {
      id: tuckMotion
      target: body
      property: "tuck"
      duration: Style.duration(tuckMotion.to > 0 ? 156 : 180)
      easing.type: Easing.OutCubic
    }

    x: window.position === "left" ? -tuck
      : window.position === "right" ? window.width - width + tuck
      : Math.round((window.width - width) / 2)
    y: window.position === "top" ? -tuck
      : window.position === "bottom" ? window.height - height + tuck
      : Math.round((window.height - height) / 2)

    AppsSlot {}

    Repeater {
      id: appRepeater
      model: window.dock ? window.dock.itemModel : null

      delegate: AppSlot {}
    }

    // With a menu open the icons hold still, so a click on the dock only
    // closes the menu, as on a Mac.
    MouseArea {
      anchors.fill: parent
      z: 2
      visible: window.menuOpen
      hoverEnabled: true
      acceptedButtons: Qt.AllButtons
      onPressed: window.closeMenu()
    }

    Rectangle {
      readonly property real at: window.spread(window.slotStart(window.dividerIndex) - window.dividerRoom / 2)
      readonly property real across: window.position === "top" || window.position === "left" ? window.edgeGap + window.edgeInset : window.innerInset

      visible: window.dividerIndex >= 0 && !window.dragging && window.insertIndex < 0
      color: Util.alpha(window.ink, 0.28)
      x: window.vertical ? across : at
      y: window.vertical ? at : across
      width: window.vertical ? window.tileSize : 1
      height: window.vertical ? 1 : window.tileSize
    }
  }
  }

  TileIcons {
    id: tileIcons
    dock: window.dock
  }

  // The name of the app under the pointer.
  Item {
    id: nameLabel

    property Item slot: null
    readonly property bool on: !!slot && window.zoomOn && !window.menuOpen
    readonly property real center: slot ? slot.along + slot.drawnCenter : 0
    readonly property real clear: window.zoomRise + window.snap(10)

    visible: opacity > 0
    opacity: on ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(80) } }
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    width: nameText.implicitWidth + window.snap(20)
    height: nameText.implicitHeight + window.snap(9)
    x: window.position === "left" ? body.x + body.width + clear
      : window.position === "right" ? body.x - clear - width
      : Math.round(Math.max(window.gap, Math.min(window.width - width - window.gap, body.x + center - width / 2)))
    y: window.position === "top" ? body.y + body.height + clear
      : window.position === "bottom" ? body.y - clear - height
      : Math.round(body.y + center - height / 2)

    // The point that leads to the icon.
    Rectangle {
      width: window.snap(9)
      height: width
      rotation: 45
      color: nameBox.color
      x: window.position === "left" ? -width / 2 : window.position === "right" ? parent.width - width / 2 : body.x + nameLabel.center - nameLabel.x - width / 2
      y: window.position === "top" ? -height / 2 : window.position === "bottom" ? parent.height - height / 2 : (parent.height - height) / 2
    }

    Rectangle {
      id: nameBox
      anchors.fill: parent
      radius: window.snap(6)
      color: window.dark ? "#3a3a40" : "#f2f2f4"
    }

    Text {
      id: nameText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: nameLabel.slot ? nameLabel.slot.name : ""
      color: window.ink
      font.family: "Inter Variable"
      font.pixelSize: window.snap(13)
    }
  }

  component Slot: Item {
    id: slot

    // Only the dragged icon is lifted while a drag is on; none of the others
    // show their name as it passes over them.
    property bool hovered: mouse.containsMouse && !window.hoverStale && !window.dragging
    property bool pressed: mouse.pressed
    property alias mouse: mouse
    property string name: ""
    // Where the slot starts along the dock, and the room before its icon.
    property real along: 0
    property real shiftBy: 0
    // How far the icon is off the dock, as it bounces.
    property real hop: 0

    readonly property bool raised: hovered || (window.menuOpen && window.menuSlot === slot)

    // Where the icon is drawn, in the slot.
    readonly property real drawnFrom: window.spread(along + window.tileGap / 2) - along
    readonly property real drawnSize: window.spread(along + window.tileGap / 2 + window.tileSize) - along - drawnFrom
    readonly property real drawnCenter: drawnFrom + drawnSize / 2
    readonly property real inset: window.edgeGap + window.edgeInset + hop
    readonly property real tileX: window.position === "left" ? inset : window.position === "right" ? width - inset - drawnSize : drawnFrom + shiftBy
    readonly property real tileY: window.position === "top" ? inset : window.position === "bottom" ? height - inset - drawnSize : drawnFrom + shiftBy

    onHoveredChanged: {
      if (hovered) nameLabel.slot = slot
      else if (nameLabel.slot === slot && window.overDock) nameLabel.slot = null
    }

    x: window.vertical ? 0 : along
    y: window.vertical ? along : 0
    width: window.vertical ? body.width : window.slotSize
    height: window.vertical ? window.slotSize : body.height

    MouseArea {
      id: mouse
      anchors.fill: parent
      // An icon risen out of the dock is still that icon.
      anchors.topMargin: window.position === "bottom" ? -hitZone.rise : 0
      anchors.bottomMargin: window.position === "top" ? -hitZone.rise : 0
      anchors.rightMargin: window.position === "left" ? -hitZone.rise : 0
      anchors.leftMargin: window.position === "right" ? -hitZone.rise : 0
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    }
  }

  component AppsSlot: Slot {
    id: appsSlot

    name: "Apps"
    shiftBy: displayedShift

    property real displayedShift: window.insertIndex >= 0 ? -window.slotSize / 2 : 0
    property point pressPoint
    property bool dragged: false

    mouse.cursorShape: window.movingDock ? Qt.ClosedHandCursor : Qt.ArrowCursor

    // Where the pointer is on the screen, which the dock's edge is chosen by.
    function screenPoint(event) {
      var at = window.origin()
      var point = appsSlot.mapToItem(window.contentItem, event.x, event.y)
      return Qt.point(at.x + point.x, at.y + point.y)
    }

    // Only the left button drags; another pressed meanwhile is no part of it.
    // A drag dropped away from the button is followed by no click to clear
    // its mark, so any press outside a drag starts clean.
    mouse.onPressed: function(event) {
      if (!window.movingDock) appsSlot.dragged = false
      if (event.button === Qt.LeftButton) appsSlot.pressPoint = Qt.point(event.x, event.y)
    }

    // Past a short way from where it was pressed, the press is a move of the
    // whole dock rather than a click. From then on the dock dims and an
    // outline shows the edge it would land on.
    mouse.onPositionChanged: function(event) {
      if (!(appsSlot.mouse.pressedButtons & Qt.LeftButton)) return
      if (!window.movingDock) {
        if (Math.hypot(event.x - appsSlot.pressPoint.x, event.y - appsSlot.pressPoint.y) < Style.space(6)) return
        window.closeMenu()
        appsSlot.dragged = true
        window.movingDock = true
      }
      window.trackMove(appsSlot.screenPoint(event))
    }

    mouse.onReleased: function(event) {
      if (!window.movingDock || event.button !== Qt.LeftButton) return
      window.trackMove(appsSlot.screenPoint(event))
      var edge = window.dock ? window.dock.moveEdge : ""
      window.endMove()
      if (edge && edge !== window.position) window.moveTo(edge)
      else if (window.autohide) hideTimer.restart()
    }

    mouse.onCanceled: {
      window.endMove()
      if (window.autohide) hideTimer.restart()
    }

    Behavior on displayedShift {
      enabled: window.animateShifts
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    mouse.onClicked: function(event) {
      // A drag ends in a release over the button, which is not a click on it.
      if (appsSlot.dragged) {
        appsSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openSettingsMenu(appsSlot)
        return
      }
      window.closeMenu()
      if (window.dock) window.dock.openApps()
    }

    AppTile {
      x: appsSlot.tileX
      y: appsSlot.tileY
      width: appsSlot.drawnSize
      height: width
      upper: "#d9dade"
      lower: "#b9bbc2"
      pressed: appsSlot.pressed && !window.movingDock
      scale: appsSlot.raised ? window.hoverScale : 1
      transformOrigin: window.popOrigin

      Behavior on scale { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

      Grid {
        id: squares

        readonly property real square: parent.width * 0.187

        anchors.centerIn: parent
        columns: 3
        spacing: parent.width * 0.07

        Repeater {
          model: ["#37d058", "#ffc31f", "#ff9417", "#e0332f", "#8f98a6", "#ff4d6d", "#8f5bf0", "#22c3a6", "#2f86f6"]

          delegate: Rectangle {
            required property color modelData

            width: squares.square
            height: width
            radius: width * 0.25
            color: modelData
          }
        }
      }
    }
  }

  component AppSlot: Slot {
    id: appSlot

    required property int index
    required property string key
    readonly property var modelData: window.dock ? window.dock.itemFor(key) : null
    readonly property bool launching: !!window.dock && window.dock.isLaunching(key)
    readonly property bool lifted: window.dragIndex === index
    property point pressPoint
    property bool dragged: false
    readonly property var entry: window.dock && modelData ? window.dock.entryFor(modelData) : null
    readonly property var fit: tileIcons.tiles[key] || null

    along: window.slotStart(index)
    name: entry && entry.name ? entry.name : key
    shiftBy: displayedShift

    // Slots between where the dragged app was and where it would land step
    // aside to make room; the dragged one follows the pointer.
    readonly property real shift: window.insertIndex >= 0 ? (index >= window.insertIndex ? 1 : -1) * window.slotSize / 2
      : !window.dragging ? 0
      : lifted ? window.dragOffset
      : (window.dragIndex < index && index <= window.dropIndex) ? -window.slotSize
      : (window.dropIndex <= index && index < window.dragIndex) ? window.slotSize
      : 0
    property real displayedShift: shift

    // Only while dragging: once the drop reorders the slots, they are already
    // where they were shown.
    Behavior on displayedShift {
      enabled: window.animateShifts && ((window.dragging && !appSlot.lifted) || window.insertIndex >= 0)
      NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    z: lifted ? 1 : 0

    // The slot, and the pointer handling in it, stays where it is; only the
    // icon moves. Reading the pointer through a slot that moves with it would
    // feed each move back into the next.
    function bodyPoint(event) {
      return appSlot.mapToItem(body, event.x, event.y)
    }

    mouse.onPressed: function(event) {
      appSlot.dragged = false
      if (event.button === Qt.LeftButton) appSlot.pressPoint = appSlot.bodyPoint(event)
    }

    mouse.onPositionChanged: function(event) {
      if (!(appSlot.mouse.pressedButtons & Qt.LeftButton)) return
      var point = appSlot.bodyPoint(event)
      var delta = window.vertical ? point.y - appSlot.pressPoint.y : point.x - appSlot.pressPoint.x
      // A press that wanders is a drag in the making, not a click.
      if (Math.hypot(point.x - appSlot.pressPoint.x, point.y - appSlot.pressPoint.y) > Style.space(4)) appSlot.dragged = true
      if (!window.dragging) {
        if (Math.abs(delta) < Style.space(6)) return
        window.closeMenu()
        // The landing slot first: with the dragged slot set and no landing
        // slot yet, every slot before it would count as in between and step
        // aside for a moment.
        window.dropIndex = appSlot.index
        window.dragIndex = appSlot.index
      }
      if (!appSlot.lifted) return
      window.dragOffset = delta
      window.dropIndex = DockModel.dropIndex(appSlot.index, window.slotOffset(appSlot.index, delta), window.slotSize, appRepeater.count)
    }

    mouse.onReleased: function(event) {
      if (!appSlot.lifted) return
      window.dropPoint = appSlot.mapToItem(body, event.x, event.y)
      var from = window.dragIndex
      var to = window.dropIndex
      appSlot.dragged = true
      window.endDrag()
      window.dock.moveItem(from, to)
    }

    mouse.onCanceled: if (appSlot.lifted) window.endDrag()

    mouse.onClicked: function(event) {
      // A drag ends in a release over the app, which is not a click on it.
      if (appSlot.dragged) {
        appSlot.dragged = false
        return
      }
      if (event.button === Qt.RightButton) {
        window.openMenu(appSlot.modelData, appSlot)
        return
      }
      window.closeMenu()
      if (event.button === Qt.MiddleButton) window.dock.launch(appSlot.modelData)
      else window.dock.activate(appSlot.modelData)
    }

    AppTile {
      x: appSlot.tileX
      y: appSlot.tileY
      width: appSlot.drawnSize
      height: width
      largest: window.tileSize * 1.65
      pixelRatio: window.devicePixelRatio
      fit: appSlot.fit
      source: !appSlot.fit || !appSlot.modelData ? "" : appSlot.fit.source || window.dock.iconFor(appSlot.modelData)
      pressed: appSlot.pressed && !window.dragging
      scale: appSlot.lifted ? 1.12 : appSlot.raised ? window.hoverScale : 1
      transformOrigin: window.popOrigin

      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    // An open app has a dot by the screen's edge.
    Rectangle {
      readonly property real across: window.edgeGap + (window.edgeInset - width) / 2 - window.snap(0.8)
      readonly property real at: appSlot.drawnCenter + appSlot.shiftBy - width / 2

      visible: !!appSlot.modelData && appSlot.modelData.windows.length > 0
      width: window.snap(3.6)
      height: width
      radius: width / 2
      color: Util.alpha(window.ink, 0.85)
      x: window.position === "left" ? across : window.position === "right" ? parent.width - across - width : at
      y: window.position === "top" ? across : window.position === "bottom" ? parent.height - across - height : at
    }

    // An app that is starting bounces until its window is there, and lands
    // before it stops. With animations off it holds still.
    SequentialAnimation {
      running: appSlot.launching && !Style.reduceMotion
      loops: Animation.Infinite
      alwaysRunToEnd: true

      NumberAnimation { target: appSlot; property: "hop"; from: 0; to: window.tileSize * 0.55; duration: Style.duration(330); easing.type: Easing.OutQuad }
      NumberAnimation { target: appSlot; property: "hop"; to: 0; duration: Style.duration(330); easing.type: Easing.InQuad }
    }
  }

  component MenuRow: MacMenuRow { ink: window.ink }

  BorderSurface {
    id: menu

    readonly property var item: window.menuItem
    readonly property bool hasEntry: !!item && !!window.dock && !!window.dock.entryFor(item)
    readonly property bool running: !!item && item.windows.length > 0

    visible: window.contentShown && (!!item || window.settingsMenu)
    width: Math.max(Style.space(140), Math.ceil(submenu.widestIn(menuColumn, true))) + padding * 2
    height: menuColumn.implicitHeight + padding * 2
    x: window.popupX(window.menuSlot, menu)
    y: window.popupY(window.menuSlot, menu)
    radius: Style.space(10)
    color: window.dark ? Qt.rgba(0.16, 0.16, 0.18, 0.82) : Qt.rgba(0.96, 0.96, 0.97, 0.85)
    borderSpec: Object.assign({}, Border.surfaceSpec("popups", "border", window.ink, Style.normalBorderWidth), { color: Util.alpha(window.ink, 0.2), gradient: null })
    padding: Style.space(5)

    Column {
      id: menuColumn
      x: menu.contentLeftInset
      y: menu.contentTopInset
      width: menu.width - menu.contentLeftInset - menu.contentRightInset

      MenuRow {
        id: positionRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.position")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "position"
        onHoveredChanged: if (hovered) window.openSubmenu = "position"
        onTriggered: window.openSubmenu = "position"
      }

      MenuRow {
        id: layoutRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.layout")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "layout"
        onHoveredChanged: if (hovered) window.openSubmenu = "layout"
        onTriggered: window.openSubmenu = "layout"
      }

      MenuRow {
        id: visibilityRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.visibility")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "visibility"
        onHoveredChanged: if (hovered) window.openSubmenu = "visibility"
        onTriggered: window.openSubmenu = "visibility"
      }

      MenuRow {
        id: backgroundRow
        visible: window.settingsMenu
        text: Commons.I18n.t("dock.background")
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "background"
        onHoveredChanged: if (hovered) window.openSubmenu = "background"
        onTriggered: window.openSubmenu = "background"
      }

      MenuRow {
        id: animationRow
        visible: window.settingsMenu
        text: "Animation"
        submenu: true
        submenuBefore: window.submenuBefore
        highlighted: window.openSubmenu === "animation"
        onHoveredChanged: if (hovered) window.openSubmenu = "animation"
        onTriggered: window.openSubmenu = "animation"
      }

      MenuRow {
        visible: menu.hasEntry && menu.running
        text: Commons.I18n.t("dock.newWindow")
        onTriggered: {
          window.dock.launch(menu.item)
          window.closeMenu()
        }
      }

      MenuRow {
        visible: menu.hasEntry
        text: menu.item && menu.item.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
        onTriggered: {
          window.dock.setPinned(menu.item.key, !menu.item.pinned)
          window.closeMenu()
        }
      }

      MenuRow {
        visible: menu.running
        text: Commons.I18n.t("dock.quit")
        onTriggered: {
          window.dock.quit(menu.item)
          window.closeMenu()
        }
      }
    }
  }

  BorderSurface {
    id: submenu

    // Wide enough for its longest choice with its tick, which a translation
    // can make longer than any in English: of the choices showing, or of every
    // submenu's.
    function widestOf(showing) {
      return widestIn(submenuColumn, showing)
    }

    function widestIn(column, showing) {
      var width = 0
      for (var i = 0; i < column.children.length; i++) {
        var choice = column.children[i]
        if ((choice.visible || !showing) && choice.contentWidth > width) width = choice.contentWidth
      }
      return width
    }
    readonly property Item row: window.openSubmenu === "position" ? positionRow
      : window.openSubmenu === "layout" ? layoutRow
      : window.openSubmenu === "visibility" ? visibilityRow
      : window.openSubmenu === "background" ? backgroundRow
      : window.openSubmenu === "animation" ? animationRow
      : null

    visible: menu.visible && window.settingsMenu && !!row
    width: Math.max(Style.space(140), Math.ceil(widestOf(true))) + padding * 2
    height: submenuColumn.implicitHeight + padding * 2
    x: window.submenuX(submenu)
    y: window.submenuY(row, submenu)
    radius: Style.space(10)
    color: window.dark ? Qt.rgba(0.16, 0.16, 0.18, 0.82) : Qt.rgba(0.96, 0.96, 0.97, 0.85)
    borderSpec: Object.assign({}, Border.surfaceSpec("popups", "border", window.ink, Style.normalBorderWidth), { color: Util.alpha(window.ink, 0.2), gradient: null })
    padding: Style.space(5)

    Column {
      id: submenuColumn
      x: submenu.contentLeftInset
      y: submenu.contentTopInset
      width: submenu.width - submenu.contentLeftInset - submenu.contentRightInset

      Repeater {
        model: [["top", Commons.I18n.t("dock.positionTop")], ["bottom", Commons.I18n.t("dock.positionBottom")], ["left", Commons.I18n.t("dock.positionLeft")], ["right", Commons.I18n.t("dock.positionRight")]]

        // Each row acts, then closes the menu: the actions read its item.
        delegate: MenuRow {
          required property var modelData

          // The bar's edge is no place for the dock, so it isn't offered.
          visible: window.openSubmenu === "position" && modelData[0] !== window.barEdge
          text: modelData[1]
          checked: window.position === modelData[0]
          onTriggered: {
            if (modelData[0] !== window.position) window.moveTo(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["dwindle", Commons.I18n.t("dock.layoutTiling")], ["floating", Commons.I18n.t("dock.layoutFloating")], ["scrolling", Commons.I18n.t("dock.layoutScrolling")]]

        delegate: MenuRow {
          required property var modelData

          visible: window.openSubmenu === "layout"
          text: modelData[1]
          // The layout of the workspace being looked at, which picking one
          // switches along with the default.
          checked: !!window.dock && (window.dock.modes[window.workspaceId] || "dwindle") === modelData[0]
          onTriggered: {
            window.setLayout(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["always", Commons.I18n.t("dock.visibilityAlways")], ["first-app", Commons.I18n.t("dock.visibilityFirstApp")], ["hidden", Commons.I18n.t("dock.visibilityHidden")]]

        delegate: MenuRow {
          required property var modelData

          visible: window.openSubmenu === "visibility"
          text: modelData[1]
          checked: !!window.dock && window.dock.visibility === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock visibility " + modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["wave", "Wave"], ["single", "One Icon"], ["none", "None"]]

        delegate: MenuRow {
          required property var modelData

          visible: window.openSubmenu === "animation"
          text: modelData[1]
          checked: settings.animation === modelData[0]
          onTriggered: {
            settings.setAnimation(modelData[0])
            window.closeMenu()
          }
        }
      }

      Repeater {
        model: [["auto", Commons.I18n.t("dock.backgroundAuto")], ["glassy", Commons.I18n.t("dock.backgroundGlassy")], ["none", Commons.I18n.t("dock.backgroundClear")]]

        delegate: MenuRow {
          required property var modelData

          visible: window.openSubmenu === "background"
          text: modelData[1]
          checked: !!window.dock && window.dock.background === modelData[0]
          onTriggered: {
            Util.execDetached("omarchy-dock background " + modelData[0])
            window.closeMenu()
          }
        }
      }
    }
  }
}
