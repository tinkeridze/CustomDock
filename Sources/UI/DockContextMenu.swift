import AppKit

private final class DockMenuButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class DockMenuSymbol: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class DockMenuTitle: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class DockMenuPane: NSView {
    private let textColor: NSColor
    private let selectedTextColor: NSColor

    private struct Row {
        let item: NSMenuItem
        let frame: CGRect
    }

    private let rows: [Row]
    private let highlight = NSView()
    private var titles: [Int: DockMenuTitle] = [:]
    var choose: ((DockMenuPane, Int) -> Void)?
    var selected: Int? {
        didSet {
            guard oldValue != selected else { return }
            if let oldValue { titles[oldValue]?.textColor = textColor }
            highlight.isHidden = selected == nil
            if let selected {
                highlight.frame = rows[selected].frame
                titles[selected]?.textColor = selectedTextColor
            }
        }
    }

    init(menu: NSMenu, appearance: NSAppearance?) {
        let light = appearance?.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        textColor = light ? NSColor(white: 0.14, alpha: 1) : NSColor(srgbRed: 0.88, green: 0.88, blue: 0.89, alpha: 1)
        selectedTextColor = light ? .black : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1)
        let disabledTextColor = NSColor(srgbRed: 0.53, green: 0.53, blue: 0.54, alpha: 1)
        let font = NSFont.systemFont(ofSize: 13)
        let titleInset: CGFloat = 17
        let chevronSpace: CGFloat = 14
        let titleWidth = menu.items.map { item in
            let width = (item.title as NSString).size(withAttributes: [.font: font]).width
            return width + (item.submenu == nil ? 0 : chevronSpace)
        }.max() ?? 0
        let width = max(132, ceil(titleWidth) + 2 * titleInset)
        let rowHeight: CGFloat = 24
        let separatorHeight: CGFloat = 10
        let height = 12 + menu.items.reduce(CGFloat.zero) { $0 + ($1.isSeparatorItem ? separatorHeight : rowHeight) }
        var top = height - 6
        rows = menu.items.map { item in
            let height = item.isSeparatorItem ? separatorHeight : rowHeight
            top -= height
            return Row(item: item, frame: CGRect(x: 6, y: top, width: width - 12, height: height))
        }
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: height))
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        highlight.isHidden = true
        highlight.wantsLayer = true
        highlight.layer?.cornerRadius = 6
        highlight.layer?.backgroundColor = (light ? NSColor(white: 0.78, alpha: 1) :
            NSColor(srgbRed: 0.46, green: 0.46, blue: 0.48, alpha: 1)).cgColor
        addSubview(highlight)

        for (index, row) in rows.enumerated() {
            if row.item.isSeparatorItem {
                let line = NSBox(frame: CGRect(x: 12, y: row.frame.midY, width: width - 24, height: 1))
                line.boxType = .separator
                addSubview(line)
                continue
            }
            let button = DockMenuButton(title: "", target: self, action: #selector(press(_:)))
            button.tag = index
            button.isBordered = false
            button.isEnabled = row.item.isEnabled
            button.frame = row.frame
            button.autoresizingMask = [.width]
            button.setAccessibilityLabel(row.item.title)
            button.setAccessibilityRole(.menuItem)
            addSubview(button)

            let title = DockMenuTitle(labelWithString: row.item.title)
            title.font = font
            title.textColor = row.item.isEnabled ? textColor : disabledTextColor
            title.lineBreakMode = .byTruncatingTail
            title.setAccessibilityElement(false)
            let titleHeight = ceil(title.intrinsicContentSize.height)
            let accessoryWidth = row.item.submenu == nil ? 0 : chevronSpace
            title.frame = CGRect(x: titleInset, y: round(row.frame.midY - titleHeight / 2),
                                 width: width - 2 * titleInset - accessoryWidth, height: titleHeight)
            title.autoresizingMask = [.width]
            addSubview(title)
            titles[index] = title

            if row.item.state == .on { addSymbol("checkmark", x: 6, y: row.frame.midY) }
            if row.item.submenu != nil {
                let chevron = addSymbol("chevron.right", x: width - 22, y: row.frame.midY)
                chevron.autoresizingMask = [.minXMargin]
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    @discardableResult
    private func addSymbol(_ name: String, x: CGFloat, y: CGFloat) -> DockMenuSymbol {
        let symbol = DockMenuSymbol(frame: CGRect(x: x, y: y - 5, width: 10, height: 10))
        symbol.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        symbol.contentTintColor = textColor
        symbol.setAccessibilityElement(false)
        addSubview(symbol)
        return symbol
    }

    @objc private func press(_ sender: NSButton) { choose?(self, sender.tag) }

    func item(at index: Int) -> NSMenuItem { rows[index].item }

    func screenFrame(for index: Int) -> CGRect {
        window?.convertToScreen(convert(rows[index].frame, to: nil)) ?? .zero
    }

    func row(at point: CGPoint) -> Int? {
        guard let window else { return nil }
        let point = convert(window.convertPoint(fromScreen: point), from: nil)
        guard visibleRect.contains(point) else { return nil }
        return rows.indices.first { index in
            let item = rows[index].item
            return item.isEnabled && !item.isSeparatorItem && rows[index].frame.contains(point)
        }
    }

    @discardableResult
    func moveSelection(by step: Int, startingWith prefix: String? = nil) -> Bool {
        let choices = rows.indices.filter {
            let item = rows[$0].item
            return item.isEnabled && !item.isSeparatorItem && (prefix.map { item.title.lowercased().hasPrefix($0) } ?? true)
        }
        guard !choices.isEmpty else { return false }
        if let selected, let current = choices.firstIndex(of: selected) {
            self.selected = choices[(current + step + choices.count) % choices.count]
        } else {
            selected = step > 0 ? choices.first : choices.last
        }
        if let selected { scrollToVisible(rows[selected].frame) }
        return true
    }
}

private final class DockMenuDismissalFilter {
    private struct Tracking {
        let contains: (CGPoint) -> Bool
        let close: () -> Void
    }

    private var tracking: Tracking?
    private var discardingClick = false
    private var tap: CFMachPort?
    private var localMonitor: Any?
    private var desktopTop: CGFloat = 0

    deinit {
        if let tap { CFMachPortInvalidate(tap) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }

    func start(contains: @escaping (CGPoint) -> Bool, close: @escaping () -> Void) {
        tracking = Tracking(contains: contains, close: close)
        desktopTop = NSScreen.screens.first?.frame.maxY ?? 0
        if tap == nil { installTap() }
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        if localMonitor == nil {
            let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                guard let self else { return event }
                let type: CGEventType
                switch event.type {
                case .leftMouseDown: type = .leftMouseDown
                case .leftMouseDragged: type = .leftMouseDragged
                case .leftMouseUp: type = .leftMouseUp
                default: return event
                }
                let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
                return discard(type, at: point, control: event.modifierFlags.contains(.control)) ? nil : event
            }
        }
    }

    func stop() {
        tracking = nil
        stopIfIdle()
    }

    private func stopIfIdle() {
        guard tracking == nil, !discardingClick else { return }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
    }

    private func installTap() {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let filter = Unmanaged<DockMenuDismissalFilter>.fromOpaque(context).takeUnretainedValue()
                return filter.discard(type, event: event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            NSLog("CustomDock could not intercept menu-dismissal clicks in other apps")
            return
        }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        let eventTracking = CFRunLoopMode(rawValue: RunLoop.Mode.eventTracking.rawValue as CFString)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, eventTracking)
    }

    private func discard(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, tracking != nil || discardingClick { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let point = CGPoint(x: event.location.x, y: desktopTop - event.location.y)
        return discard(type, at: point, control: event.flags.contains(.maskControl))
    }

    private func discard(_ type: CGEventType, at point: CGPoint, control: Bool) -> Bool {
        switch type {
        case .leftMouseDragged:
            return discardingClick
        case .leftMouseUp:
            guard discardingClick else { return false }
            discardingClick = false
            stopIfIdle()
            return true
        case .leftMouseDown:
            discardingClick = false
            guard !control, let active = tracking, !active.contains(point) else {
                stopIfIdle()
                return false
            }
            // Finish consuming this gesture even after its click has closed the menu.
            discardingClick = true
            tracking = nil
            DispatchQueue.main.async(execute: active.close)
            return true
        default:
            return false
        }
    }
}

final class DockContextMenu {
    private static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))

    private struct Popup {
        let panel: DockCalloutPanel
        let pane: DockMenuPane
        let parentRow: Int?
    }

    private struct Aim {
        let parent: Int
        var route: SubmenuAim
    }

    private var popups: [Popup] = []
    private var keyboardLevel = 0
    private var lastMouse: CGPoint?
    private var submenuAim: Aim?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let dismissalFilter = DockMenuDismissalFilter()
    private var onClose: (() -> Void)?

    var isOpen: Bool { !popups.isEmpty }

    func show(_ menu: NSMenu, above icon: CGRect, on screen: NSScreen,
              keepingOpenIn hitRegions: [CGRect], onClose: @escaping () -> Void) {
        guard !isOpen else { return }
        let appearance = NSApp.effectiveAppearance
        let root = makePopup(menu, appearance: appearance)
        let available = screen.visibleFrame.insetBy(dx: 4, dy: 4)
        let gap: CGFloat = 36
        let maxHeight = min(available.height - DockCalloutPanel.tipHeight, max(32, available.maxY - icon.maxY - gap))
        let size = CGSize(width: min(root.pane.frame.width, available.width),
                          height: min(root.pane.frame.height, maxHeight))
        let scroll = setBody(of: root, size: size)
        popups.append(root)
        lastMouse = NSEvent.mouseLocation
        self.onClose = onClose
        root.panel.show(above: icon, size: size, left: icon.midX - 24, gap: gap, on: screen)
        scrollToTop(scroll)
        root.panel.makeKey()

        dismissalFilter.start { [weak self] point in
            self?.popups.contains { $0.panel.containsMenuPoint(point) } ?? false
        } close: { [weak self, weak window = root.panel] in
            guard let self, let window, popups.first?.panel === window else { return }
            close()
        }

        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.close() }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown { return handleKey(event) ? nil : event }
            if popups.contains(where: { event.window === $0.panel }) { return event }
            let isSecondary = event.type == .rightMouseDown ||
                (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            if event.type == .leftMouseDown, !isSecondary { return event }
            let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
            if isSecondary, hitRegions.contains(where: { $0.contains(point) }) { return nil }
            close()
            return event
        }
    }

    func close() {
        guard isOpen else { return }
        dismissalFilter.stop()
        let closing = popups
        popups.removeAll()
        dismiss(closing)
        keyboardLevel = 0
        submenuAim = nil
        lastMouse = nil
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        let callback = onClose
        onClose = nil
        callback?()
    }

    func trackMouse(at point: CGPoint, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard isOpen, lastMouse != point || submenuAim?.route.isTraversing == true else { return }
        let previous = lastMouse ?? point
        lastMouse = point

        let level = popups.lastIndex { $0.panel.frame.contains(point) }
        if let level {
            keyboardLevel = level
            if let aim = submenuAim, level > aim.parent { submenuAim = nil }
            let pane = popups[level].pane
            let row = pane.row(at: point)
            if let row, pane.item(at: row).submenu != nil {
                pane.selected = row
                showSubmenu(from: row, in: level)
                beginSubmenuAim(at: point, from: level)
                return
            }
            if submenuAim?.route.protects(point, after: previous, now: now) == true { return }
            closeSubmenus(after: level)
            pane.selected = row
        } else if submenuAim?.route.protects(point, after: previous, now: now) != true {
            closeSubmenus(after: 0)
            popups[0].pane.selected = nil
        }
    }

    private func makePopup(_ menu: NSMenu, appearance: NSAppearance?, parentRow: Int? = nil) -> Popup {
        let panel = DockCalloutPanel(level: Self.level, interactive: true, appearance: appearance)
        let pane = DockMenuPane(menu: menu, appearance: appearance)
        pane.choose = { [weak self] pane, index in
            guard let self, let level = popups.firstIndex(where: { $0.pane === pane }) else { return }
            choose(row: index, in: level)
        }
        return Popup(panel: panel, pane: pane, parentRow: parentRow)
    }

    private func setBody(of popup: Popup, size: CGSize) -> NSScrollView? {
        guard popup.pane.frame.height > size.height else {
            popup.panel.setBody(popup.pane)
            return nil
        }
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        popup.pane.setFrameSize(CGSize(width: size.width, height: popup.pane.frame.height))
        popup.pane.autoresizingMask = [.width]
        scroll.documentView = popup.pane
        popup.panel.setBody(scroll)
        return scroll
    }

    private func scrollToTop(_ scroll: NSScrollView?) {
        guard let scroll, let document = scroll.documentView else { return }
        let y = max(0, document.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func choose(row: Int, in level: Int) {
        let pane = popups[level].pane
        let item = pane.item(at: row)
        guard item.isEnabled else { return }
        if item.submenu != nil {
            pane.selected = row
            showSubmenu(from: row, in: level)
            let point = NSEvent.mouseLocation
            if pane.screenFrame(for: row).contains(point) { beginSubmenuAim(at: point, from: level) }
        } else if let action = item.action {
            close()
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    private func showSubmenu(from row: Int, in level: Int, selectFirst: Bool = false) {
        if popups.indices.contains(level + 1), popups[level + 1].parentRow == row {
            if selectFirst { enterSubmenu(in: level + 1) }
            return
        }
        let parent = popups[level]
        guard let screen = parent.panel.screen, let submenu = parent.pane.item(at: row).submenu else { return }
        closeSubmenus(after: level)
        let child = makePopup(submenu, appearance: parent.panel.appearance, parentRow: row)
        let visible = screen.visibleFrame.insetBy(dx: 4, dy: 4)
        let size = CGSize(width: min(child.pane.frame.width, visible.width),
                          height: min(child.pane.frame.height, visible.height))
        let overlap: CGFloat = 4
        let nextX = parent.panel.frame.maxX - overlap
        let x = nextX + size.width <= visible.maxX ? nextX : max(visible.minX, parent.panel.frame.minX - size.width + overlap)
        let top = min(visible.maxY, parent.pane.screenFrame(for: row).maxY + 6)
        let frame = CGRect(x: x, y: max(visible.minY, top - size.height), width: size.width, height: size.height).integral
        let scroll = setBody(of: child, size: size)
        popups.append(child)
        child.panel.show(in: frame)
        scrollToTop(scroll)
        if selectFirst { enterSubmenu(in: level + 1) }
    }

    private func enterSubmenu(in level: Int) {
        submenuAim = nil
        keyboardLevel = level
        popups[level].pane.moveSelection(by: 1)
    }

    private func beginSubmenuAim(at point: CGPoint, from level: Int) {
        guard popups.indices.contains(level + 1) else { return }
        let parent = popups[level].panel.frame
        let child = popups[level + 1].panel.frame
        submenuAim = Aim(parent: level, route: SubmenuAim(from: point, toward: child, opensRight: child.midX > parent.midX))
    }

    private func closeSubmenus(after level: Int) {
        submenuAim = nil
        let first = level + 1
        guard first < popups.count else { return }
        let closing = Array(popups[first...])
        popups.removeSubrange(first...)
        keyboardLevel = min(keyboardLevel, level)
        let hadKeyWindow = closing.contains { $0.panel.isKeyWindow }
        dismiss(closing)
        if hadKeyWindow { popups.first?.panel.makeKey() }
    }

    private func dismiss(_ closing: [Popup]) {
        for popup in closing.reversed() {
            popup.panel.hide()
            popup.panel.setBody(nil)
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard popups.contains(where: { event.window === $0.panel }) else { return false }
        let level = keyboardLevel
        let pane = popups[level].pane
        switch event.keyCode {
        case 53:
            close()
        case 125, 126:
            pane.moveSelection(by: event.keyCode == 125 ? 1 : -1)
            closeSubmenus(after: level)
        case 123:
            closeSubmenus(after: max(0, level - 1))
        case 124:
            if let index = pane.selected, pane.item(at: index).submenu != nil {
                showSubmenu(from: index, in: level, selectFirst: true)
            }
        case 36, 49, 76:
            if let index = pane.selected { choose(row: index, in: level) }
        default:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  let prefix = event.charactersIgnoringModifiers?.lowercased(), !prefix.isEmpty,
                  pane.moveSelection(by: 1, startingWith: prefix) else { return false }
            closeSubmenus(after: level)
        }
        return true
    }
}
