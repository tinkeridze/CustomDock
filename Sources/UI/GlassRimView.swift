import AppKit

final class GlassRimView: NSView {
    private static let reflectedLight = CGGradient(
        colorSpace: CGColorSpaceCreateDeviceGray(),
        colorComponents: [1, 0.24, 1, 0.19, 1, 0.07, 1, 0.17],
        locations: [0, 0.21, 0.75, 1], count: 4
    )
    private static let innerShade = CGGradient(
        colorSpace: CGColorSpaceCreateDeviceGray(),
        colorComponents: [0.02, 0, 0.02, 0.02, 0.02, 0.16],
        locations: [0, 0.48, 1], count: 3
    )

    private var cornerRadius: CGFloat = 0

    func update(frame: CGRect, cornerRadius: CGFloat) {
        let shapeChanged = self.frame.size != frame.size || self.cornerRadius != cornerRadius
        self.frame = frame
        self.cornerRadius = cornerRadius
        if shapeChanged { needsDisplay = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let pixel = 1 / (window?.backingScaleFactor ?? 1)
        let width = max(pixel, 0.8)
        if let shadow = Self.innerShade {
            stroke(shadow, in: context, width: width, inset: width * 1.5)
        }
        if let reflection = Self.reflectedLight {
            stroke(reflection, in: context, width: width, inset: width / 2)
        }
    }

    private func stroke(_ gradient: CGGradient, in context: CGContext, width: CGFloat, inset: CGFloat) {
        let rect = bounds.insetBy(dx: inset, dy: inset)
        guard !rect.isEmpty else { return }
        let radius = max(0, cornerRadius - inset)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        context.addPath(path)
        context.setLineWidth(width)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(
            gradient, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }
}
