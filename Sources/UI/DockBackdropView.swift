import AppKit
import ObjectiveC

final class DockBackdropView: NSView {
    private let glass = NSGlassEffectView()
    private let backdrop = makeBackdrop()
    private let shade = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.style = .clear
        addSubview(glass)

        if let backdrop {
            wantsLayer = true
            layerUsesCoreImageFilters = false
            layer?.masksToBounds = true
            shade.backgroundColor = NSColor(srgbRed: 0.20, green: 0.20, blue: 0.20, alpha: 0.22).cgColor
            layer?.addSublayer(backdrop)
            layer?.addSublayer(shade)
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(updateTransparency),
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
            )
            updateTransparency()
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(frame: CGRect, cornerRadius: CGFloat) {
        self.frame = frame
        glass.frame = bounds
        glass.cornerRadius = cornerRadius
        guard let backdrop else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = cornerRadius
        backdrop.frame = bounds
        shade.frame = bounds
        CATransaction.commit()
    }

    @objc private func updateTransparency() {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        backdrop?.isHidden = reduceTransparency
        shade.isHidden = reduceTransparency
        glass.isHidden = !reduceTransparency
    }

    // AppKit doesn't expose a blur radius for Liquid Glass. Resolve the compositor
    // objects at runtime so the standard glass remains available if they change.
    private static func makeBackdrop() -> CALayer? {
        let makeLayer = NSSelectorFromString("layer")
        let makeFilter = NSSelectorFromString("filterWithType:")
        let inputKeys = NSSelectorFromString("inputKeys")
        guard let layerType = NSClassFromString("CABackdropLayer"),
              let filterType = NSClassFromString("CAFilter"),
              class_getClassMethod(layerType, makeLayer) != nil,
              class_getClassMethod(filterType, makeFilter) != nil else { return nil }

        let layerFactory: AnyObject = layerType
        let filterFactory: AnyObject = filterType
        guard let layer = layerFactory.perform(makeLayer)?.takeUnretainedValue() as? CALayer,
              layer.responds(to: NSSelectorFromString("setWindowServerAware:")),
              layer.responds(to: NSSelectorFromString("setScale:")),
              let blur = filterFactory.perform(makeFilter, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject,
              blur.responds(to: inputKeys),
              let keys = blur.perform(inputKeys)?.takeUnretainedValue() as? [String],
              keys.contains("inputRadius"), keys.contains("inputNormalizeEdges") else { return nil }

        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(0.5, forKey: "scale")
        blur.setValue(5.0, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        layer.filters = [blur]
        return layer
    }
}
