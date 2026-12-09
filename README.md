# CustomDock

CustomDock is a Swift and AppKit replacement for the visible macOS Dock. It provides a bottom-edge panel with its own appearance, motion, and menus while using the system Dock as the source of items and actions. The `main` branch is the base for customizing that experience.

## What is implemented

### System Dock integration

Move the pointer to the bottom of a display to reveal the panel. Click an item to open or activate it, and right-click or Control-click for contextual actions. CustomDock mirrors the system Dock’s order, item names, separators, running indicators, and badges. The row can include apps, files, folders, minimized windows, and Trash, according to what the system Dock exposes. For a tile that points to an existing file, the panel uses its macOS file icon. Other tiles use an SF Symbol chosen by item type.

A serial background queue polls the system Dock’s Accessibility tree every 200 ms. Each item’s attributes are fetched together. A partial read from the same process leaves the most recent complete snapshot in place. CustomDock reconnects when the Dock process changes. The UI receives only changed snapshots. If the items and their order are the same, running indicators and badges update on the existing buttons, preserving the row and its hover state. Item activation uses the system Dock’s Accessibility press action, which lets the system handle the behavior of each tile. [SystemDock.swift](Sources/System/SystemDock.swift)

### Panel windows and input

The shelf lives in a transparent, borderless, nonactivating `NSPanel` at the system Dock’s window level. The panel is centered at the bottom of the display under the pointer. It is configured to join Spaces, and it resets its placement after a Space or display configuration change. Item names and menus use separate callout panels so they can extend above the shelf. The name callout passes mouse events through, while menus can take keyboard focus. [DockController.swift](Sources/UI/DockController.swift) · [DockCallout.swift](Sources/UI/DockCallout.swift)

A rectangular panel is larger than the visible shelf, especially when it reserves space for enlarged icons. Mouse input passes through its unused area. Transparent button regions extend each icon’s click target down to the screen edge and split the gaps between neighbors at the same boundaries used for hover. These regions follow the animated layout, so the icon a user highlights is also the one they can click from below. Badges scale with their icons and stay inside their bounds. [DockGeometry.swift](Sources/UI/DockGeometry.swift) · [DockButton.swift](Sources/UI/DockButton.swift)

### Reveal, hide, and magnification

The reveal trigger requires the pointer to dwell for 180 ms in the bottom 8 points of a display. Moving to another display starts a new dwell timer. A brief grace period gives the pointer time to leave and return. After a tile opens, the panel waits for the pointer to leave the edge before it can reveal again.

The slide moves the shelf, icons, and badges together inside a fixed, clipped window. It uses a 260 ms quadratic transition calculated from elapsed time. Returning during a hide starts the reveal from the shelf’s current position. This avoids a jump when the direction changes and keeps the current magnified row intact during the slide.

Magnification uses a cosine falloff around the pointer, so neighboring icons grow by progressively smaller amounts. The layout reserves expansion space and scales to fit narrower displays or longer rows. As icon widths change, it shifts the row around the hovered position to keep the target under the pointer where the window bounds allow. The main run loop interpolates icon sizes and the hover anchor at a nominal 60 Hz. With Reduce Motion enabled, the slide and hover interpolation are skipped. [DockGeometry.swift](Sources/UI/DockGeometry.swift) · [DockController.swift](Sources/UI/DockController.swift)

### Glass and appearance

The shelf combines a blurred backdrop and a subtle tint with a separately drawn rim. To set an explicit blur radius, the custom backdrop resolves a private Core Animation layer and filter at runtime. It checks the required capabilities and falls back to the standard `NSGlassEffectView` if they are unavailable. The same standard view handles Reduce Transparency when custom blur is available. The backdrop and rim follow the live shelf geometry, and the rim redraws when its size or display scale changes. [DockBackdropView.swift](Sources/UI/DockBackdropView.swift) · [GlassRimView.swift](Sources/UI/GlassRimView.swift)

### Context menus

CustomDock builds a small contextual menu from the tile’s state. It offers Open, Show in Finder, Show or Hide, Quit, and applicable Dock options such as Keep in Dock, Remove from Dock, and Open at Login. Availability depends on the item. The app builds its own menu before making any request to the native menu. When a Dock option is selected, it finds and invokes the corresponding enabled action in the system Dock’s menu and dismisses any native menu it opened for that action. Native labels are resolved separately from CustomDock’s displayed strings. [SystemDock.swift](Sources/System/SystemDock.swift)

Menus adapt to light and dark appearance, stay within the display’s usable frame, and scroll when too tall. Submenus open on the side that fits. A short-lived pointer corridor allows diagonal motion into a submenu without closing it on the way. It expires if the pointer stops making progress or turns away. The menus support arrow keys, type-to-select, Return or Space, Escape, and outside-click dismissal. While a menu is open, a scoped event tap can consume the outside-click gesture through mouse-up, preventing accidental activation of a window behind the menu. Event monitors still handle dismissal when the tap is unavailable. [DockContextMenu.swift](Sources/UI/DockContextMenu.swift)

### Startup, recovery, and checks

The launcher waits for the panel to report a usable Dock snapshot before applying system Dock auto-hide and setting its reveal delays to 20 seconds. The system Dock process continues to supply the item list and actions. The launcher saves the original preferences under `outputs/state/` and restores both the values and the absence of keys on stop. Startup failure triggers recovery, and the snapshot is kept if recovery needs to be retried. File locks prevent duplicate instances and serialize start and stop operations. [customdock](customdock) · [DockApplication.swift](Sources/App/DockApplication.swift)

The build assembles and ad hoc signs the app bundle locally. With `--check`, it runs focused checks for display-edge detection, reveal timing, slide progression and reversal, magnification and bounds, click targets, badge placement, and submenu traversal. [build.sh](scripts/build.sh) · [GeometryChecks.swift](Checks/GeometryChecks.swift)

## What is outside the base scope

- **System Dock ownership.** The system Dock manages pinned items, order, drag-and-drop, folder stack behavior, and desktop assignments. Use its controls for those operations. CustomDock reflects the resulting item list and delegates supported actions.
- **Window management and application menus.** Minimized windows appear as system Dock entries. Window previews, a window switcher, and application-specific shortcuts beyond the documented contextual actions are outside the base feature set.
- **Personalization.** The base uses a single horizontal, auto-hiding shelf and system-provided icons. Appearance and layout are edited in Swift. Per-app artwork, alternate placement, and a graphical settings editor are outside the base feature set.
- **Packaging and startup.** The supported setup is a local build on Apple Silicon with macOS 26 and an explicit launch from the checkout. The build uses the macOS 26 SDK and its AppKit glass view.

## Build and run

Requires macOS 26 on Apple Silicon and the Xcode Command Line Tools with the macOS 26 SDK.

```sh
./scripts/build.sh --check
./customdock start
```

On first launch, grant CustomDock access in **System Settings → Privacy & Security → Accessibility**, then run `./customdock start` again. Use `./customdock stop` before rebuilding or removing the checkout. It closes the panel and restores the system Dock settings.

## Add a language

CustomDock matches its bundled translations against the preferred macOS languages and falls back to English. The base ships with English menu strings. To add a language, copy `Resources/en.lproj/DockMenu.strings` to a new language directory such as `Resources/fr.lproj/`. Translate the values and keep the keys. The build includes each language directory.

## Source layout

- `Sources/App/` contains the entry point and menu localization.
- `Sources/System/` integrates with the macOS Dock.
- `Sources/UI/` renders the panel and handles interaction.
- `Resources/` contains app metadata and translations.
- `Checks/` contains the tests run by `--check`.
- `outputs/` holds the local app bundle and the Dock settings snapshot. Git ignores it.

[MIT License](LICENSE)
