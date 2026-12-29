# Omarchy Mac Dock

A macOS-style look for the [Omarchy](https://omarchy.org) dock. It is a copy of Omarchy's own dock with new drawing code, so pinning, dragging, auto-hide and the `omarchy dock` commands work as before.

## Features

- A rounded glass panel, with proportions measured from the macOS Dock
- Each app's original icon on a rounded tile, instead of theme-coloured icons
- The app's name beside the icon you point at
- A dot for each open app, and a line between pinned apps and other open ones
- A bounce while an app opens
- macOS-style right-click menus
- Works at the bottom, left and right of the screen

## Hover animation

Right-click the grid button, then choose **Animation**:

| Choice | Effect |
|---|---|
| Wave | Icons near the pointer grow and move aside |
| One Icon | Only the icon under the pointer grows (default) |
| None | Nothing grows |

The choice is saved in `~/.config/mac-dock.json`.

## Install

Made and tested on Omarchy 4.6.3. It needs ImageMagick to fit the icons to their tiles. The text uses the Inter Variable font if you have it.

```bash
omarchy plugin add https://github.com/rachitdhaka/omarchy-mac-dock.git --enable
```

If it does not appear, or the old dock is still there, restart the shell:

```bash
omarchy restart shell
```

To go back to Omarchy's dock:

```bash
omarchy plugin disable rachitdhaka.dock
```

## Files

| File | Contents |
|---|---|
| `DockWindow.qml` | How the dock is drawn, changed from Omarchy's |
| `AppTile.qml`, `MacMenuRow.qml` | The icon tiles and menu rows |
| `TileIcons.qml`, `tile-icons.sh` | Find each original icon and fit it to its tile |
| `DockSettings.qml` | The animation choice |
| `MacDock.qml` | Gives the dock its settings and the app library |
| `Dock.qml`, `DockModel.js`, `AppGrid.qml`, `AppLibrary.qml`, `AppSearch.js` | Omarchy's own code, unchanged |
| `DockMovePreview.qml` | Omarchy's, with rounder corners |

## Known limits

- Updates to Omarchy's dock do not reach this copy on their own.
- The all-apps grid keeps Omarchy's look.
- After editing the files, run `omarchy restart shell` to see the change.

## Credits

Based on the dock from [Omarchy](https://github.com/omacom/omarchy), used under the MIT licence in `LICENSE-omarchy`. Not affiliated with Apple or Omarchy.
