import AppKit

private final class DockBadge: NSView {
    let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemRed.cgColor
        setAccessibilityElement(false)
        label.alignment = .center
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(in icon: CGRect, isFlipped: Bool) {
        let height = DockBadgeGeometry.height(for: icon)
        label.font = .systemFont(ofSize: max(1, height * 0.52), weight: .medium)
        let textSize = label.intrinsicContentSize
        frame = DockBadgeGeometry.frame(in: icon, textWidth: textSize.width, isFlipped: isFlipped)
        layer?.cornerRadius = height / 2
        let textHeight = min(height, textSize.height)
        let textInset = height * 0.18
        label.frame = CGRect(x: textInset, y: (height - textHeight) / 2,
                             width: max(0, bounds.width - 2 * textInset), height: textHeight)
    }
}

final class DockButton: NSButton {
    var showMenu: ((DockButton) -> Void)?
    private var badge: DockBadge?

    func setBadge(_ text: String?) {
        guard badge?.label.stringValue != text else { return }
        setAccessibilityValue(text)
        guard let text else {
            badge?.removeFromSuperview()
            badge = nil
            return
        }
        if badge == nil {
            let badgeView = DockBadge()
            addSubview(badgeView)
            badge = badgeView
        }
        badge?.label.stringValue = text
        badge?.fit(in: bounds, isFlipped: isFlipped)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        badge?.fit(in: bounds, isFlipped: isFlipped)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let showMenu else { return false }
        showMenu(self)
        return true
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu?(self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu?(self)
        } else {
            super.mouseDown(with: event)
        }
    }
}
