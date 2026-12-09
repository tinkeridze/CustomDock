import AppKit
import ApplicationServices
import CoreServices

struct SystemDockTile: Equatable {
    let element: AXUIElement
    let subrole: String
    let title: String
    let url: URL?
    let badge: String?
    let isRunning: Bool

    var isSeparator: Bool { subrole == kAXSeparatorDockItemSubrole }

    var application: Bundle? {
        guard subrole == kAXApplicationDockItemSubrole, let url, url.isFileURL else { return nil }
        return Bundle(url: url)
    }

    var icon: NSImage? {
        if let url, url.isFileURL, FileManager.default.fileExists(atPath: url.path) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        let symbol: String
        switch subrole {
        case kAXTrashDockItemSubrole: symbol = "trash"
        case kAXFolderDockItemSubrole: symbol = "folder"
        case kAXMinimizedWindowDockItemSubrole: symbol = "macwindow"
        case kAXApplicationDockItemSubrole: symbol = "app"
        case kAXURLDockItemSubrole: symbol = "link"
        default: symbol = "doc"
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    }

    func isSameSlot(as other: Self) -> Bool {
        CFEqual(element, other.element) && subrole == other.subrole && title == other.title && url == other.url
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isSameSlot(as: rhs) && lhs.badge == rhs.badge && lhs.isRunning == rhs.isRunning
    }
}

enum SystemDockMenuEntry {
    case submenu(String, [Self])
    case item(String, enabled: Bool = true, checked: Bool = false, action: SystemDockMenuAction)
}

enum SystemDockOption {
    case keepInDock, removeFromDock, openAtLogin

    var menuItem: (key: String, label: DockMenuLabel) {
        switch self {
        case .keepInDock: ("KEEP_IN_DOCK", .keepInDock)
        case .removeFromDock: ("REMOVE_FROM_DOCK", .removeFromDock)
        case .openAtLogin: ("OPEN_AT_LOGIN", .openAtLogin)
        }
    }
}

enum SystemDockMenuAction {
    case open, reveal, hide, show, quit
    case dockOption(SystemDockOption, checked: Bool? = nil)
}

final class SystemDock {
    private let queue = DispatchQueue(label: "local.customdock.system-dock", qos: .userInitiated)
    private let pollTimer: DispatchSourceTimer
    private let onChange: ([SystemDockTile]?) -> Void
    private var dock: AXUIElement?
    private var dockPID: pid_t?
    private var published: [SystemDockTile]?

    static func requestAccess() -> Bool {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    init(onChange: @escaping ([SystemDockTile]?) -> Void) {
        self.onChange = onChange
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.15)
        pollTimer = DispatchSource.makeTimerSource(queue: queue)
        pollTimer.setEventHandler { [weak self] in self?.poll() }
        pollTimer.schedule(deadline: .now(), repeating: .milliseconds(200), leeway: .milliseconds(25))
        pollTimer.resume()
    }

    deinit { pollTimer.cancel() }

    func perform(_ action: String, on tile: SystemDockTile) {
        queue.async { [weak self] in
            guard let self, published?.contains(where: { $0.isSameSlot(as: tile) }) == true else { return }
            let result = AXUIElementPerformAction(tile.element, action as CFString)
            if result != .success && result != .cannotComplete {
                NSLog("System Dock action %@ failed: %d", action, result.rawValue)
            }
            poll()
        }
    }

    func readMenu(for tile: SystemDockTile, completion: @escaping ([SystemDockMenuEntry]) -> Void) {
        queue.async { [weak self] in
            let entries = self?.menu(for: tile) ?? []
            DispatchQueue.main.async { completion(entries) }
        }
    }

    func selectMenuItem(_ action: SystemDockMenuAction, on tile: SystemDockTile) {
        queue.async { [weak self] in
            guard let self, let current = currentTile(matching: tile) else { return }
            let app = Self.runningApplication(for: current.application)
            switch action {
            case .open:
                AXUIElementPerformAction(current.element, kAXPressAction as CFString)
            case .reveal:
                guard let url = current.url, url.isFileURL else { return }
                DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            case .hide:
                _ = app?.hide()
            case .show:
                _ = app?.unhide()
                _ = app?.activate(options: [])
            case .quit:
                _ = app?.terminate()
            case .dockOption(let option, let checked):
                performDockOption(option, checked: checked, on: current)
            }
            poll()
        }
    }

    private func currentTile(matching tile: SystemDockTile) -> SystemDockTile? {
        published?.first { $0.isSameSlot(as: tile) }
    }

    private func menu(for tile: SystemDockTile) -> [SystemDockMenuEntry] {
        guard let tile = currentTile(matching: tile) else { return [] }
        if tile.subrole == kAXTrashDockItemSubrole { return [.item(DockMenuLabel.open.title, action: .open)] }
        let bundle = tile.application
        let app = Self.runningApplication(for: bundle)
        var entries: [SystemDockMenuEntry] = []
        if tile.subrole == kAXApplicationDockItemSubrole {
            let isFinder = bundle?.bundleIdentifier.map { $0 == "com.apple.finder" } ?? (tile.title == "Finder")
            if !isFinder { entries.append(.submenu(DockMenuLabel.options.title, Self.applicationOptions(for: tile))) }
        } else if let url = tile.url, url.isFileURL, FileManager.default.fileExists(atPath: url.path) {
            entries.append(.submenu(DockMenuLabel.options.title, [.item(DockMenuLabel.showInFinder.title, action: .reveal)]))
        }
        if let app {
            entries.append(app.isHidden ? .item(DockMenuLabel.show.title, action: .show) : .item(DockMenuLabel.hide.title, action: .hide))
            if app.bundleIdentifier != "com.apple.finder" { entries.append(.item(DockMenuLabel.quit.title, action: .quit)) }
        } else {
            entries.append(.item(DockMenuLabel.open.title, action: .open))
        }
        return entries
    }

    private static func applicationOptions(for tile: SystemDockTile) -> [SystemDockMenuEntry] {
        let pin: SystemDockOption = isPinned(tile.url) ? .removeFromDock : .keepInDock
        let login = SystemDockOption.openAtLogin
        let opensAtLogin = isLoginItem(tile.url)
        let canReveal = tile.url.map { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) } == true
        return [
            .item(pin.menuItem.label.title, action: .dockOption(pin)),
            .item(login.menuItem.label.title, checked: opensAtLogin == true, action: .dockOption(login, checked: opensAtLogin)),
            .item(DockMenuLabel.showInFinder.title, enabled: canReveal, action: .reveal)
        ]
    }

    private static func isPinned(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] ?? []
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return tiles.contains { tile in
            guard let data = tile["tile-data"] as? [String: Any],
                  let file = data["file-data"] as? [String: Any],
                  let location = file["_CFURLString"],
                  let savedURL = Self.url(from: location),
                  savedURL.isFileURL else { return false }
            return savedURL.resolvingSymlinksInPath().standardizedFileURL.path == path
        }
    }

    private static func isLoginItem(_ url: URL?) -> Bool? {
        guard let url, url.isFileURL else { return nil }
        // ServiceManagement can only query registrations belonging to the current app.
        let listType = kLSSharedFileListSessionLoginItems.takeUnretainedValue()
        guard let list = LSSharedFileListCreate(nil, listType, nil)?.takeRetainedValue(),
              let entries = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() else { return nil }
        let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        var unresolved = false
        for entry in entries as NSArray {
            let value = entry as CFTypeRef
            guard CFGetTypeID(value) == LSSharedFileListItemGetTypeID() else { continue }
            let item = unsafeBitCast(value, to: LSSharedFileListItem.self)
            guard let itemURL = LSSharedFileListItemCopyResolvedURL(item, flags, nil)?.takeRetainedValue() as URL?,
                  itemURL.isFileURL else {
                unresolved = true
                continue
            }
            if itemURL.resolvingSymlinksInPath().standardizedFileURL.path == path { return true }
        }
        return unresolved ? nil : false
    }

    private static let dockMenuBundle = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dock")
        .flatMap { Bundle(url: $0) }
        .map(DockMenuLabel.localizedBundle(for:))

    private static func nativeMenuTitles(_ item: (key: String, label: DockMenuLabel)) -> Set<String> {
        let english = item.label.rawValue
        let localized = dockMenuBundle?.localizedString(forKey: item.key, value: english, table: "DockMenus")
        return item.label.translations.union([localized ?? english])
    }

    private static let optionsTitles = nativeMenuTitles(("OPTIONS", .options))

    private static func contextualMenu(for tile: SystemDockTile) -> AXUIElement? {
        menu(in: children(of: tile.element))
    }

    private func performDockOption(_ option: SystemDockOption, checked: Bool?, on tile: SystemDockTile) {
        let existingMenu = Self.contextualMenu(for: tile)
        var root = existingMenu
        if root == nil {
            let result = AXUIElementPerformAction(tile.element, kAXShowMenuAction as CFString)
            guard result == .success || result == .cannotComplete else { return }
            for attempt in 0..<5 {
                if attempt > 0 { Thread.sleep(forTimeInterval: 0.02) }
                root = Self.contextualMenu(for: tile)
                if root != nil { break }
            }
        }
        guard let root else { return }
        defer {
            if existingMenu == nil, let shown = Self.contextualMenu(for: tile), CFEqual(root, shown) {
                let result = AXUIElementPerformAction(root, kAXCancelAction as CFString)
                if result != .success, let pid = dockPID {
                    // Send Escape only to the Dock process if this menu is still open.
                    if let shown = Self.contextualMenu(for: tile), CFEqual(root, shown) {
                        for isDown in [true, false] {
                            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: isDown)?.postToPid(pid)
                        }
                    }
                }
            }
        }
        guard let options = Self.children(of: root)?.first(where: {
            (Self.attribute(kAXTitleAttribute, of: $0) as? String).map(Self.optionsTitles.contains) == true
        }), let menu = Self.menu(in: Self.children(of: options)) else { return }
        let menuItem = option.menuItem
        let titles = Self.nativeMenuTitles(menuItem)
        let matches = (Self.children(of: menu) ?? []).filter {
            (Self.attribute(kAXTitleAttribute, of: $0) as? String).map(titles.contains) == true
        }
        guard matches.count == 1, let item = matches.first, Self.isEnabled(item) else { return }
        if let checked, Self.isChecked(item) != checked { return }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        if result != .success && result != .cannotComplete {
            NSLog("System Dock option %@ failed: %d", menuItem.key, result.rawValue)
        }
    }

    private static func isChecked(_ item: AXUIElement) -> Bool {
        guard let mark = attribute(kAXMenuItemMarkCharAttribute, of: item) as? String else { return false }
        return !mark.isEmpty
    }

    private static func runningApplication(for bundle: Bundle?) -> NSRunningApplication? {
        guard let bundle, let bundleID = bundle.bundleIdentifier else { return nil }
        let path = bundle.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path
        }
    }

    private static func isEnabled(_ item: AXUIElement) -> Bool {
        attribute(kAXEnabledAttribute, of: item) as? Bool == true
    }

    private static func menu(in elements: [AXUIElement]?) -> AXUIElement? {
        elements?.first { attribute(kAXRoleAttribute, of: $0) as? String == kAXMenuRole }
    }

    private func poll() {
        guard AXIsProcessTrusted(), let process = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.dock"
        ).first(where: { !$0.isTerminated }) else {
            dock = nil
            dockPID = nil
            publish(nil)
            return
        }
        if dockPID != process.processIdentifier {
            dockPID = process.processIdentifier
            dock = AXUIElementCreateApplication(process.processIdentifier)
            publish(nil)
        }
        guard let dock,
              let children = Self.children(of: dock),
              let list = children.first(where: { Self.attribute(kAXRoleAttribute, of: $0) as? String == kAXListRole }),
              let elements = Self.children(of: list), !elements.isEmpty else { return }

        var tiles: [SystemDockTile] = []
        for element in elements {
            guard let values = Self.attributes(Self.tileAttributes, of: element) else { return }
            guard values[0] as? String == kAXDockItemRole || values[1] as? String == kAXSeparatorDockItemSubrole else {
                continue
            }
            let tile = SystemDockTile(
                element: element,
                subrole: values[1] as? String ?? "",
                title: values[2] as? String ?? "",
                url: Self.url(from: values[3]),
                badge: (values[4] as? String).flatMap { $0.isEmpty ? nil : $0 },
                isRunning: values[5] as? Bool ?? false
            )
            tiles.append(tile)
        }
        if !tiles.isEmpty { publish(tiles) }
    }

    private func publish(_ tiles: [SystemDockTile]?) {
        guard tiles != published else { return }
        published = tiles
        DispatchQueue.main.async { [onChange] in onChange(tiles) }
    }

    private static let tileAttributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXURLAttribute,
        "AXStatusLabel", kAXIsApplicationRunningAttribute
    ] as CFArray

    private static func attributes(_ names: CFArray, of element: AXUIElement) -> [Any]? {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &result) == .success,
              let values = result as? [Any], values.count == CFArrayGetCount(names) else { return nil }
        return values
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(of element: AXUIElement) -> [AXUIElement]? {
        attribute(kAXChildrenAttribute, of: element) as? [AXUIElement]
    }

    private static func url(from value: Any) -> URL? {
        if let url = value as? URL { return url }
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string.hasPrefix("/") ? URL(fileURLWithPath: string) : URL(string: string)
    }
}
