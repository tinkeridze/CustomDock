import AppKit

final class DockCalloutPanel: NSPanel {
    static let tipHeight: CGFloat = 9
    private static let radius: CGFloat = 10
    private let shape = CAShapeLayer()
    private let body = NSView()
    private let interactive: Bool
    private var tipX: CGFloat?
    private var outlineSize: CGSize = .zero

    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }

    init(level: NSWindow.Level, interactive: Bool = false, appearance: NSAppearance? = NSAppearance(named: .darkAqua)) {
        self.interactive = interactive
        let container = NSView()
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.appearance = appearance
        contentView = container
        let outlineView = NSView()
        outlineView.autoresizingMask = [.width, .height]
        outlineView.wantsLayer = true
        outlineView.layer?.addSublayer(shape)
        let light = appearance?.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        shape.fillColor = (light ? NSColor(white: 0.95, alpha: 1) :
            NSColor(srgbRed: 44.0 / 255, green: 44.0 / 255, blue: 46.0 / 255, alpha: 1)).cgColor
        shape.strokeColor = NSColor(white: light ? 0 : 1, alpha: 0.19).cgColor
        shape.lineWidth = 1
        container.addSubview(outlineView)
        container.addSubview(body)
        body.clipsToBounds = true
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = !interactive
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .canJoinAllApplications]
    }

    func setBody(_ view: NSView?) {
        body.subviews.removeAll()
        if let view {
            view.frame = body.bounds
            view.autoresizingMask = [.width, .height]
            body.addSubview(view)
        }
    }

    func show(above icon: CGRect, size: CGSize, left: CGFloat, gap: CGFloat, on screen: NSScreen) {
        let available = screen.visibleFrame.insetBy(dx: 4, dy: 4)
        let width = min(size.width, available.width)
        let height = size.height + Self.tipHeight
        let x = round(min(max(left, available.minX), available.maxX - width))
        let y = round(min(icon.maxY + gap - Self.tipHeight, available.maxY - height))
        let tip = min(max(icon.midX - x, 22), width - 22)
        show(in: CGRect(x: x, y: y, width: width, height: height), tip: tip)
    }

    func show(in frame: CGRect, tip: CGFloat? = nil) {
        if outlineSize != frame.size || tipX != tip {
            outlineSize = frame.size
            tipX = tip
            updateOutline()
        }
        if self.frame != frame { setFrame(frame, display: true) }
        if !isVisible { orderFrontRegardless() }
    }

    func hide() {
        if isVisible { orderOut(nil) }
    }

    func containsMenuPoint(_ point: CGPoint) -> Bool {
        isVisible && frame.contains(point) && shape.path?.contains(convertPoint(fromScreen: point)) == true
    }

    private func updateOutline() {
        let bounds = CGRect(origin: .zero, size: outlineSize)
        let base = tipX == nil ? 0 : Self.tipHeight
        body.frame = CGRect(x: 0, y: base, width: bounds.width, height: bounds.height - base)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        shape.path = makeOutline(in: bounds.insetBy(dx: 0.5, dy: 0.5), base: base)
        CATransaction.commit()
        invalidateShadow()
    }

    private func makeOutline(in rect: CGRect, base: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let minX = rect.minX
        let maxX = rect.maxX
        let top = rect.maxY
        let bottom = rect.minY + base
        let radius = min(Self.radius, (top - bottom) / 2)
        path.move(to: CGPoint(x: minX + radius, y: bottom))
        if let tipX {
            path.addLine(to: CGPoint(x: tipX - 10, y: bottom))
            path.addQuadCurve(to: CGPoint(x: tipX - 2, y: rect.minY + 1.5),
                              control: CGPoint(x: tipX - 7, y: bottom))
            path.addQuadCurve(to: CGPoint(x: tipX + 2, y: rect.minY + 1.5),
                              control: CGPoint(x: tipX, y: rect.minY - 0.5))
            path.addQuadCurve(to: CGPoint(x: tipX + 10, y: bottom),
                              control: CGPoint(x: tipX + 7, y: bottom))
        }
        path.addArc(tangent1End: CGPoint(x: maxX, y: bottom), tangent2End: CGPoint(x: maxX, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: maxX, y: top), tangent2End: CGPoint(x: minX, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: minX, y: top), tangent2End: CGPoint(x: minX, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: minX, y: bottom), tangent2End: CGPoint(x: maxX, y: bottom), radius: radius)
        path.closeSubpath()
        return path
    }
}

final class DockApplicationName {
    private let label = NSTextField(labelWithString: "")
    private let panel = DockCalloutPanel(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1))

    init() {
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.setAccessibilityElement(false)
        let content = NSView()
        label.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10)
        ])
        panel.setBody(content)
    }

    func show(_ name: String, above icon: CGRect, on screen: NSScreen) {
        if label.stringValue != name { label.stringValue = name }
        let size = CGSize(width: max(50, ceil(label.intrinsicContentSize.width) + 22), height: 25)
        panel.show(above: icon, size: size, left: icon.midX - size.width / 2, gap: 23, on: screen)
    }

    func hide() {
        panel.hide()
    }
}
