import AppKit
import ApplicationServices

private extension NSScreen {
    var dockScreenID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

final class DockController: NSObject {
    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    private let content = NSView()
    private let shelf = NSView()
    private let glassBackdrop = DockBackdropView(frame: .zero)
    private let glassRim = GlassRimView()
    private let applicationName = DockApplicationName()
    private let contextMenu = DockContextMenu()
    private var buttons: [DockButton] = []
    private var underIconButtons: [Int: DockButton] = [:]
    private var dots: [NSView] = []
    private var systemDock: SystemDock?
    private var systemTiles: [SystemDockTile] = []
    private var systemMenuRequest: UUID?
    private var suppressUntilEdgeExit = false
    private var timer: Timer?
    private var edge = EdgeTrigger()
    private var activeScreen: UInt32?
    private var geometry: DockGeometry?
    private var sizes: [CGFloat] = []
    private var lastInside: TimeInterval = 0
    private var glassFrame: CGRect = .zero
    private var iconFrames: [CGRect] = []
    private var anchor: CGFloat?
    private var slide: DockSlide?

    private var shelfTop: CGFloat {
        max(glassFrame.maxY, iconFrames.lazy.map(\.maxY).max() ?? 0)
    }

    init(onSystemDockReady: @escaping () -> Void) {
        super.init()
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .canJoinAllApplications]
        panel.ignoresMouseEvents = true
        panel.contentView = content
        content.clipsToBounds = true
        content.addSubview(shelf)

        shelf.addSubview(glassBackdrop)
        glassRim.wantsLayer = true
        shelf.addSubview(glassRim)
        systemDock = SystemDock { [weak self] tiles in
            self?.updateSystemTiles(tiles ?? [])
            if tiles != nil { onSystemDockReady() }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(resetPlacement), name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(resetPlacement), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func addSlot(index: Int, tile: SystemDockTile) {
        let button = DockButton(frame: .zero)
        button.tag = index
        button.title = ""
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.image = tile.isSeparator ? nil : tile.icon
        button.setAccessibilityLabel(tile.title)
        button.target = self
        button.action = #selector(openItem(_:))
        button.showMenu = { [weak self] button in self?.showSystemMenu(for: button) }
        shelf.addSubview(button)
        buttons.append(button)
        button.isHidden = tile.isSeparator

        if !tile.isSeparator {
            let hitButton = DockButton(frame: .zero)
            hitButton.title = ""
            hitButton.isTransparent = true
            hitButton.isBordered = false
            hitButton.target = button
            hitButton.action = #selector(NSButton.performClick(_:))
            hitButton.showMenu = { [weak self, weak button] _ in
                if let button { self?.showSystemMenu(for: button) }
            }
            hitButton.refusesFirstResponder = true
            hitButton.setAccessibilityElement(false)
            content.addSubview(hitButton, positioned: .above, relativeTo: shelf)
            underIconButtons[index] = hitButton
        }

        let dot = NSView()
        dot.wantsLayer = true
        dot.setAccessibilityElement(false)
        shelf.addSubview(dot)
        dots.append(dot)
    }

    private func updateSystemTiles(_ tiles: [SystemDockTile]) {
        let sameSlots = tiles.count == systemTiles.count && zip(tiles, systemTiles).allSatisfy { tile, previous in
            tile.isSameSlot(as: previous)
        }
        systemTiles = tiles
        if !sameSlots {
            closeContextMenu()
            buttons.forEach { $0.removeFromSuperview() }
            dots.forEach { $0.removeFromSuperview() }
            underIconButtons.values.forEach { $0.removeFromSuperview() }
            buttons.removeAll()
            dots.removeAll()
            underIconButtons.removeAll()
            for (index, tile) in tiles.enumerated() {
                addSlot(index: index, tile: tile)
            }
            relayoutVisiblePanel()
        }
        for (index, tile) in tiles.enumerated() {
            buttons[index].setBadge(tile.badge)
            dots[index].isHidden = !tile.isRunning && !tile.isSeparator
        }
    }

    @objc private func resetPlacement() {
        closeContextMenu()
        hide()
        edge = EdgeTrigger()
    }

    private func show(on screen: NSScreen, id: UInt32, mouse: CGPoint, now: TimeInterval) {
        applicationName.hide()
        panel.orderOut(nil)
        activeScreen = id
        lastInside = now
        layoutPanel(on: screen, mouse: mouse)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let restingY = DockSlide.bottomInset
        shelf.setFrameOrigin(NSPoint(x: 0, y: reducedMotion ? restingY : -shelfTop))
        layoutUnderIconButtons()
        slide = reducedMotion ? nil : DockSlide(startY: shelf.frame.minY, endY: restingY, startedAt: now)
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
    }

    private func layoutPanel(on screen: NSScreen, mouse: CGPoint) {
        let frame = screen.frame
        let separators = Set(systemTiles.indices.filter { systemTiles[$0].isSeparator })
        let layout = DockGeometry(count: systemTiles.count, availableWidth: frame.width - 16, separators: separators)
        geometry = layout
        panel.setFrame(
            CGRect(x: frame.midX - layout.width / 2, y: frame.minY,
                   width: layout.width, height: layout.height + DockSlide.bottomInset),
            display: true
        )
        shelf.setFrameSize(content.bounds.size)
        let normalGlass = layout.layout(sizes: layout.sizes(near: nil), anchor: nil).glass
        anchor = DockGeometry.edgeHoverX(at: panel.convertPoint(fromScreen: mouse), under: normalGlass)
        sizes = layout.sizes(near: anchor)
        render(layout, anchor: anchor)
    }

    private func advanceSlide(now: TimeInterval, reducedMotion: Bool) {
        guard let slide else { return }
        let progress = reducedMotion || slide.startY == slide.endY ? 1 : DockSlide.progress(elapsed: now - slide.startedAt)
        shelf.setFrameOrigin(NSPoint(x: 0, y: slide.origin(at: progress)))
        layoutUnderIconButtons()
        if progress == 1 {
            self.slide = nil
            if slide.isHiding { hide() }
        }
    }

    private func hide() {
        applicationName.hide()
        panel.orderOut(nil)
        panel.ignoresMouseEvents = true
        activeScreen = nil
        geometry = nil
        slide = nil
    }

    @objc private func tick() {
        let mouse = NSEvent.mouseLocation
        if contextMenu.isOpen {
            contextMenu.trackMouse(at: mouse)
            return
        }
        guard systemMenuRequest == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
        let screenID = screen?.dockScreenID
        let atEdge = screen.map { EdgeTrigger.contains(mouse, in: $0.frame) } ?? false
        if suppressUntilEdgeExit {
            if !atEdge { suppressUntilEdgeExit = false }
            return
        }
        let requested = edge.update(screen: atEdge ? screenID : nil, now: now)
        if let requested, requested != activeScreen, let screen, !systemTiles.isEmpty {
            show(on: screen, id: requested, mouse: mouse, now: now)
        }
        guard let activeScreen, let geometry else { return }

        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let point = panel.convertPoint(fromScreen: mouse)
        let shelfPoint = shelf.convert(point, from: content)
        let sameScreen = screenID == activeScreen
        let insidePanel = sameScreen && content.bounds.contains(point)
        let overGlass = glassFrame.contains(shelfPoint)
        let overIcon = iconFrames.contains { $0.contains(shelfPoint) }
        let iconSlot = insidePanel ? DockGeometry.hoverIndex(at: shelfPoint, in: iconFrames) : nil
        let underIcon = iconSlot.map { underIconButtons[$0]?.frame.contains(point) == true } ?? false
        let overContent = insidePanel && (overGlass || overIcon || underIcon)
        let edgeHoverX = sameScreen ? DockGeometry.edgeHoverX(at: point, under: glassFrame) : nil
        let restingTop = DockSlide.bottomInset + shelfTop
        if sameScreen && (atEdge || point.y <= restingTop) {
            lastInside = now
            if slide?.isHiding == true {
                slide = DockSlide(startY: shelf.frame.minY, endY: DockSlide.bottomInset, startedAt: now)
            }
        } else if now - lastInside > 0.24 && slide?.isHiding != true {
            slide = DockSlide(startY: shelf.frame.minY, endY: -shelfTop, startedAt: now)
        }

        if panel.ignoresMouseEvents == overContent { panel.ignoresMouseEvents = !overContent }
        if let slide {
            // Slide the current row as a unit, including enlarged icons.
            advanceSlide(now: now, reducedMotion: reducedMotion)
            if slide.isHiding {
                applicationName.hide()
            } else {
                updateApplicationName(for: iconSlot, on: screen)
            }
            return
        }
        let hoverX: CGFloat? = overContent || iconSlot != nil ? point.x : edgeHoverX
        let targetSizes = geometry.sizes(near: hoverX)
        let rate: CGFloat = reducedMotion ? 1 : 0.24
        let previousAnchor = anchor
        let previousSizes = sizes
        if let hoverX {
            anchor = anchor.map { $0 + (hoverX - $0) * rate } ?? hoverX
        } else if let previous = anchor {
            anchor = previous + (geometry.width / 2 - previous) * rate
        }
        sizes = zip(sizes, targetSizes).map { previous, target in
            abs(previous - target) < 0.15 ? target : previous + (target - previous) * rate
        }
        if hoverX == nil && sizes == targetSizes { anchor = nil }
        if sizes != previousSizes || anchor != previousAnchor { render(geometry, anchor: anchor) }
        updateApplicationName(for: iconSlot, on: screen)
    }

    private func updateApplicationName(for slot: Int?, on screen: NSScreen?) {
        guard let slot, let screen, !buttons[slot].isHidden else {
            applicationName.hide()
            return
        }
        let button = buttons[slot]
        let icon = panel.convertToScreen(button.convert(button.bounds, to: nil))
        let title = systemTiles[slot].title
        if title.isEmpty { applicationName.hide() } else { applicationName.show(title, above: icon, on: screen) }
    }

    private func render(_ geometry: DockGeometry, anchor: CGFloat?) {
        let layout = geometry.layout(sizes: sizes, anchor: anchor)
        glassFrame = layout.glass
        iconFrames = layout.icons
        let cornerRadius = 21 * geometry.scale
        glassBackdrop.update(frame: glassFrame, cornerRadius: cornerRadius)
        glassRim.update(frame: glassFrame, cornerRadius: cornerRadius)
        let dotSize = 4.5 * geometry.scale
        let dotColor = NSColor.labelColor.withAlphaComponent(0.65).cgColor
        for (index, icon) in iconFrames.enumerated() {
            buttons[index].frame = icon
            if geometry.separators.contains(index) {
                dots[index].frame = CGRect(x: icon.midX - 0.5, y: glassFrame.height * 0.2,
                                           width: 1, height: glassFrame.height * 0.6)
                dots[index].layer?.cornerRadius = 0.5
            } else {
                dots[index].frame = CGRect(x: icon.midX - dotSize / 2, y: 5 * geometry.scale,
                                           width: dotSize, height: dotSize)
                dots[index].layer?.cornerRadius = dotSize / 2
            }
            dots[index].layer?.backgroundColor = dotColor
        }
        layoutUnderIconButtons()
    }

    private func layoutUnderIconButtons() {
        guard !underIconButtons.isEmpty else { return }
        let frames = DockGeometry.underIconRects(for: iconFrames, shelfY: shelf.frame.minY, inside: content.bounds)
        for (index, frame) in frames.enumerated() {
            underIconButtons[index]?.frame = frame
        }
    }

    private func relayoutVisiblePanel() {
        guard !systemTiles.isEmpty else { hide(); return }
        applicationName.hide()
        if let activeScreen, let screen = NSScreen.screens.first(where: { $0.dockScreenID == activeScreen }) {
            layoutPanel(on: screen, mouse: NSEvent.mouseLocation)
        }
    }

    private func showSystemMenu(for button: DockButton) {
        guard systemMenuRequest == nil, let tile = systemTile(for: button), let systemDock else { return }
        applicationName.hide()
        slide = nil
        shelf.setFrameOrigin(NSPoint(x: 0, y: DockSlide.bottomInset))
        layoutUnderIconButtons()
        let request = UUID()
        systemMenuRequest = request
        systemDock.readMenu(for: tile) { [weak self, weak button] entries in
            guard let self, systemMenuRequest == request else { return }
            let finish = { [weak self] in
                guard let self, systemMenuRequest == request else { return }
                systemMenuRequest = nil
                lastInside = ProcessInfo.processInfo.systemUptime
            }
            guard !entries.isEmpty, let button, systemTile(for: button) != nil, let screen = panel.screen else {
                finish()
                return
            }
            let menu = makeSystemMenu(entries, on: tile)
            let icon = panel.convertToScreen(button.convert(button.bounds, to: nil))
            var hitRegions = [icon]
            if let hit = underIconButtons[button.tag], !hit.frame.isEmpty {
                hitRegions.append(panel.convertToScreen(hit.convert(hit.bounds, to: nil)))
            }
            contextMenu.show(menu, above: icon, on: screen, keepingOpenIn: hitRegions, onClose: finish)
        }
    }

    private func closeContextMenu() {
        systemMenuRequest = nil
        contextMenu.close()
    }

    private func makeSystemMenu(_ entries: [SystemDockMenuEntry], on tile: SystemDockTile) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            switch entry {
            case .submenu(let title, let children):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.submenu = makeSystemMenu(children, on: tile)
                menu.addItem(item)
            case .item(let title, let enabled, let checked, let action):
                let item = NSMenuItem(title: title, action: #selector(selectSystemMenuItem(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = SystemMenuSelection(tile: tile, action: action)
                item.isEnabled = enabled
                item.state = checked ? .on : .off
                menu.addItem(item)
            }
        }
        return menu
    }

    private struct SystemMenuSelection {
        let tile: SystemDockTile
        let action: SystemDockMenuAction
    }

    @objc private func selectSystemMenuItem(_ sender: NSMenuItem) {
        guard let selection = sender.representedObject as? SystemMenuSelection else { return }
        systemDock?.selectMenuItem(selection.action, on: selection.tile)
    }

    @objc private func openItem(_ sender: DockButton) {
        guard let tile = systemTile(for: sender) else { return }
        hide()
        edge = EdgeTrigger()
        suppressUntilEdgeExit = true
        systemDock?.perform(kAXPressAction, on: tile)
    }

    private func systemTile(for button: DockButton) -> SystemDockTile? {
        let index = button.tag
        guard buttons.indices.contains(index), buttons[index] === button,
              systemTiles.indices.contains(index), !systemTiles[index].isSeparator else { return nil }
        return systemTiles[index]
    }

}
