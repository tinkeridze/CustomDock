import CoreGraphics
import Foundation

struct SubmenuAim {
    private let origin: CGPoint
    private let nearEdge: CGFloat
    private let bottom: CGFloat
    private let top: CGFloat
    private let direction: CGFloat
    private var startedAt: TimeInterval?
    private var lastProgressAt: TimeInterval?
    private var furthestProgress: CGFloat = 0

    var isTraversing: Bool { startedAt != nil }

    init(from origin: CGPoint, toward submenu: CGRect, opensRight: Bool) {
        self.origin = origin
        direction = opensRight ? 1 : -1
        nearEdge = opensRight ? submenu.minX : submenu.maxX
        bottom = submenu.minY - 5
        top = submenu.maxY + 5
    }

    mutating func protects(_ point: CGPoint, after previous: CGPoint, now: TimeInterval) -> Bool {
        let length = (nearEdge - origin.x) * direction
        let progress = (point.x - origin.x) * direction
        guard progress > 0, progress <= length else { return false }

        let fraction = progress / length
        let lower = origin.y + (bottom - origin.y) * fraction
        let upper = origin.y + (top - origin.y) * fraction
        guard point.y >= lower, point.y <= upper else { return false }

        let step = (point.x - previous.x) * direction
        if step < -0.5 || (step <= 0 && abs(point.y - previous.y) > 1) { return false }
        if step > 0, !isTraversing || progress - furthestProgress >= 0.75 {
            if startedAt == nil { startedAt = now }
            furthestProgress = progress
            lastProgressAt = now
        }
        guard let startedAt, let lastProgressAt else { return false }
        // A brief pause is fine, but a stalled or very long crossing must release the menu.
        return now - lastProgressAt < 0.22 && now - startedAt < 0.9
    }
}

struct DockSlide {
    static let duration: TimeInterval = 0.26
    static let bottomInset: CGFloat = 3

    let startY: CGFloat
    let endY: CGFloat
    let startedAt: TimeInterval

    var isHiding: Bool { endY < Self.bottomInset }

    static func progress(elapsed: TimeInterval) -> CGFloat {
        let fraction = min(1, max(0, elapsed / duration))
        return CGFloat(fraction * fraction)
    }

    func origin(at progress: CGFloat) -> CGFloat {
        startY + (endY - startY) * progress
    }
}

struct EdgeTrigger {
    static let depth: CGFloat = 8
    static let delay: TimeInterval = 0.18

    private var screen: UInt32?
    private var enteredAt: TimeInterval = 0

    mutating func update(screen candidate: UInt32?, now: TimeInterval) -> UInt32? {
        if candidate != screen {
            screen = candidate
            enteredAt = now
        }
        guard now - enteredAt >= Self.delay else { return nil }
        return screen
    }

    static func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        frame.contains(point) && point.y < frame.minY + depth
    }
}

enum DockBadgeGeometry {
    static func height(for icon: CGRect) -> CGFloat {
        min(23, min(icon.width, icon.height) * 0.42)
    }

    static func frame(in icon: CGRect, textWidth: CGFloat, isFlipped: Bool) -> CGRect {
        let height = height(for: icon)
        let width = min(icon.width, max(height, textWidth + height * 0.4))
        let y = isFlipped ? icon.minY : icon.maxY - height
        return CGRect(x: icon.maxX - width, y: y, width: width, height: height)
    }
}

struct DockGeometry {
    private static let normalSize: CGFloat = 61
    private static let enlargedSize: CGFloat = 128
    private static let gap: CGFloat = 7
    private static let padding: CGFloat = 12
    private static let baseline: CGFloat = 13
    private static let separatorWidth: CGFloat = 8

    let count: Int
    let width: CGFloat
    let scale: CGFloat
    let separators: Set<Int>
    private let normalCenters: [CGFloat]

    init(count: Int, availableWidth: CGFloat, separators: Set<Int> = []) {
        self.count = count
        self.separators = separators
        let widths = (0..<count).map { separators.contains($0) ? Self.separatorWidth : Self.normalSize }
        let normalWidth = widths.reduce(0, +) + CGFloat(max(0, count - 1)) * Self.gap + 2 * Self.padding
        let extraWidth = 4 * (Self.enlargedSize - Self.normalSize)
        width = min(max(availableWidth, 1), normalWidth + extraWidth)
        scale = width / (normalWidth + extraWidth)
        let scale = self.scale
        var left = (width - normalWidth * scale) / 2 + Self.padding * scale
        normalCenters = widths.map { width in
            let center = left + width * scale / 2
            left += (width + Self.gap) * scale
            return center
        }
    }

    var height: CGFloat { (Self.enlargedSize + Self.baseline + 6) * scale }
    var glassHeight: CGFloat { (Self.normalSize + Self.baseline + 10) * scale }

    static func edgeHoverX(at point: CGPoint, under glass: CGRect) -> CGFloat? {
        let edge = CGRect(x: glass.minX, y: 0, width: glass.width, height: EdgeTrigger.depth)
        return edge.contains(point) ? point.x : nil
    }

    static func underIconRects(for icons: [CGRect], shelfY: CGFloat, inside bounds: CGRect) -> [CGRect] {
        icons.indices.map { index in
            let icon = icons[index]
            let top = icon.minY + shelfY
            guard top > bounds.minY else { return .zero }
            let left = index == icons.startIndex ? icon.minX : (icons[index - 1].maxX + icon.minX) / 2
            let right = index == icons.endIndex - 1 ? icon.maxX : (icon.maxX + icons[index + 1].minX) / 2
            let rect = CGRect(x: left, y: bounds.minY, width: right - left, height: top - bounds.minY)
            let clipped = rect.intersection(bounds)
            return clipped.isNull ? .zero : clipped
        }
    }

    static func hoverIndex(at point: CGPoint, in icons: [CGRect]) -> Int? {
        for (index, icon) in icons.enumerated() {
            if point.x < icon.minX {
                guard index > 0 else { return nil }
                let previous = icons[index - 1]
                guard point.y <= max(previous.maxY, icon.maxY) else { return nil }
                let boundary = (previous.maxX + icon.minX) / 2
                return point.x < boundary ? index - 1 : index
            }
            if point.x <= icon.maxX { return point.y <= icon.maxY ? index : nil }
        }
        return nil
    }

    private var normalSize: CGFloat { Self.normalSize * scale }
    private var step: CGFloat { (Self.normalSize + Self.gap) * scale }
    func sizes(near mouseX: CGFloat?) -> [CGFloat] {
        (0..<count).map { index in
            if separators.contains(index) { return Self.separatorWidth * scale }
            guard let mouseX else { return normalSize }
            let center = normalCenters[index]
            let distance = min(1, abs(mouseX - center) / (step * 2.2))
            let weight = (1 + cos(.pi * distance)) / 2
            return normalSize + (Self.enlargedSize - Self.normalSize) * scale * weight
        }
    }

    func layout(sizes: [CGFloat], anchor: CGFloat?) -> (glass: CGRect, icons: [CGRect]) {
        let gap = Self.gap * scale
        let padding = Self.padding * scale
        var centers: [CGFloat] = []
        var rowWidth = padding
        for size in sizes {
            centers.append(rowWidth + size / 2)
            rowWidth += size + gap
        }
        rowWidth += padding - (sizes.isEmpty ? 0 : gap)

        var origin = (width - rowWidth) / 2
        if let anchor, let first = normalCenters.first, let last = normalCenters.last {
            // Keep the icon under the pointer from sliding out as its neighbors expand.
            let position = min(last, max(first, anchor))
            let upper = normalCenters.firstIndex { $0 >= position } ?? count - 1
            let lower = max(0, upper - 1)
            let span = normalCenters[upper] - normalCenters[lower]
            let fraction = span > 0 ? (position - normalCenters[lower]) / span : 0
            let center = centers[lower] + (centers[upper] - centers[lower]) * fraction
            origin = position - center
        }
        origin = min(max(0, width - rowWidth), max(0, origin))

        let glass = CGRect(x: origin, y: 0, width: rowWidth, height: glassHeight)
        let icons = zip(centers, sizes).map { center, size in
            CGRect(x: origin + center - size / 2, y: Self.baseline * scale, width: size, height: size)
        }
        return (glass, icons)
    }
}
