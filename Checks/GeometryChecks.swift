import CoreGraphics
import Foundation

@main
struct GeometryChecks {
    static func main() {
        checkSubmenuAim()
        checkBadgePlacement()
        let duration = DockSlide.duration
        precondition(DockSlide.progress(elapsed: -0.01) == 0)
        precondition(DockSlide.progress(elapsed: duration / 4) == 0.0625)
        precondition(DockSlide.progress(elapsed: duration / 2) == 0.25)
        precondition(DockSlide.progress(elapsed: duration * 3 / 4) == 0.5625)
        precondition(DockSlide.progress(elapsed: duration) == 1)
        precondition(DockSlide.progress(elapsed: duration + 0.01) == 1)

        let upper = CGRect(x: -600, y: 768, width: 1400, height: 900)
        let lower = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let side = CGRect(x: -1920, y: -200, width: 1320, height: 1000)
        precondition(EdgeTrigger.contains(CGPoint(x: 40, y: 769), in: upper))
        precondition(!EdgeTrigger.contains(CGPoint(x: 40, y: 769), in: lower))
        precondition(EdgeTrigger.contains(CGPoint(x: -800, y: -200), in: side))
        precondition(!EdgeTrigger.contains(CGPoint(x: 40, y: 767), in: lower))
        precondition(EdgeTrigger.contains(CGPoint(x: 40, y: 7), in: lower))
        precondition(EdgeTrigger.contains(CGPoint(x: -800, y: -193), in: side))
        precondition(!EdgeTrigger.contains(CGPoint(x: 40, y: 8), in: lower))

        var trigger = EdgeTrigger()
        precondition(trigger.update(screen: 1, now: 1) == nil)
        precondition(trigger.update(screen: 1, now: 1.17) == nil)
        precondition(trigger.update(screen: nil, now: 1.175) == nil)
        precondition(trigger.update(screen: 2, now: 1.19) == nil)
        precondition(trigger.update(screen: 2, now: 1.38) == 2)
        precondition(trigger.update(screen: 1, now: 1.4) == nil)
        precondition(trigger.update(screen: 1, now: 1.59) == 1)

        for width: CGFloat in [320, 640, 960, 1920] {
            let dock = DockGeometry(count: 10, availableWidth: width)
            let normal = dock.sizes(near: nil)
            let resting = dock.layout(sizes: normal, anchor: nil)
            let restingY = DockSlide.bottomInset
            let entrance = DockSlide(startY: -dock.glassHeight, endY: restingY, startedAt: 0)
            let start = entrance.origin(at: 0)
            precondition(resting.glass.maxY + start == 0)
            precondition(resting.icons.allSatisfy { $0.maxY + start <= 0 })
            precondition(abs(entrance.origin(at: 1) - restingY) < 0.001)
            if width == 1920 { precondition(normal.allSatisfy { $0 == 61 }) }
            let firstCenter = resting.icons[0].midX
            let hoveringAtEdge = DockGeometry.edgeHoverX(at: CGPoint(x: firstCenter, y: 0), under: resting.glass)
            precondition(hoveringAtEdge == firstCenter)
            precondition(DockGeometry.edgeHoverX(at: CGPoint(x: firstCenter, y: 2), under: resting.glass) == firstCenter)
            precondition(DockGeometry.edgeHoverX(at: CGPoint(x: firstCenter, y: 7), under: resting.glass) == firstCenter)
            precondition(DockGeometry.edgeHoverX(at: CGPoint(x: resting.glass.minX - 1, y: 0), under: resting.glass) == nil)
            precondition(DockGeometry.edgeHoverX(at: CGPoint(x: firstCenter, y: EdgeTrigger.depth), under: resting.glass) == nil)
            for pointer in stride(from: 0.0, through: Double(dock.width), by: 1) {
                let sizes = dock.sizes(near: pointer)
                let layout = dock.layout(sizes: sizes, anchor: pointer)
                precondition(layout.glass.minX >= 0 && layout.glass.maxX <= dock.width + 0.001)
                precondition(layout.icons.count == 10)
                precondition(layout.icons.allSatisfy { $0.minX >= 0 && $0.maxX <= dock.width && $0.maxY <= dock.height })
                precondition(zip(layout.icons, layout.icons.dropFirst()).allSatisfy { $0.maxX < $1.minX })
            }
            let expanded = dock.sizes(near: hoveringAtEdge)
            let icons = dock.layout(sizes: expanded, anchor: firstCenter).icons
            let first = icons[0]
            precondition(first.contains(CGPoint(x: firstCenter, y: first.midY)))
            for (index, icon) in icons.enumerated() {
                let underIcon = CGPoint(x: icon.midX, y: -restingY)
                precondition(DockGeometry.hoverIndex(at: underIcon, in: icons) == index)
            }
            for (index, pair) in zip(icons, icons.dropFirst()).enumerated() {
                let (left, right) = pair
                let gap = right.minX - left.maxX
                for y in [-restingY, min(left.midY, right.midY)] {
                    let nearLeft = CGPoint(x: left.maxX + gap / 4, y: y)
                    let nearRight = CGPoint(x: right.minX - gap / 4, y: y)
                    precondition(DockGeometry.hoverIndex(at: nearLeft, in: icons) == index)
                    precondition(DockGeometry.hoverIndex(at: nearRight, in: icons) == index + 1)
                }
            }
            let above = CGPoint(x: first.midX, y: first.maxY + 1)
            let outside = CGPoint(x: first.minX - 1, y: -restingY)
            precondition(DockGeometry.hoverIndex(at: above, in: icons) == nil)
            precondition(DockGeometry.hoverIndex(at: outside, in: icons) == nil)
            let exit = DockSlide(startY: restingY, endY: -first.maxY, startedAt: 0)
            precondition(exit.isHiding && first.maxY + exit.origin(at: 1) <= 0)
            let halfway = exit.origin(at: DockSlide.progress(elapsed: duration / 2))
            precondition(halfway < restingY && halfway > exit.endY)
            let reopened = DockSlide(startY: halfway, endY: restingY, startedAt: duration / 2)
            precondition(!reopened.isHiding && reopened.origin(at: 0) == halfway)
            if width == 1920 { precondition(first.width == 128 && first.minY == 13) }
        }
        checkChangingDockLayout()
        checkUnderIconRects()
        print("Geometry, badge, hover, reveal delay, and animation checks passed.")
    }

    private static func checkUnderIconRects() {
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 100)
        let icons = [CGRect(x: 10, y: 13, width: 30, height: 30), CGRect(x: 48, y: 13, width: 60, height: 60)]
        let hit = DockGeometry.underIconRects(for: icons, shelfY: 3, inside: bounds)
        precondition(hit == [CGRect(x: 10, y: 0, width: 34, height: 16), CGRect(x: 44, y: 0, width: 64, height: 16)])
        for x in [10.0, 43.0, 44.0, 107.0] {
            let index = DockGeometry.hoverIndex(at: CGPoint(x: x, y: -3), in: icons)
            precondition(hit.firstIndex { $0.contains(CGPoint(x: x, y: 0)) } == index)
        }
        precondition(DockGeometry.underIconRects(for: icons, shelfY: -14, inside: bounds) == [.zero, .zero])
    }

    private static func checkChangingDockLayout() {
        let emptyDock = DockGeometry(count: 0, availableWidth: 700)
        precondition(emptyDock.layout(sizes: [], anchor: 20).icons.isEmpty)

        for count in [3, 10, 25] {
            let dock = DockGeometry(count: count, availableWidth: 700, separators: [1])
            let normal = dock.sizes(near: nil)
            let icons = dock.layout(sizes: normal, anchor: nil).icons
            let anchor = icons[2].midX
            let expanded = dock.sizes(near: anchor)
            let layout = dock.layout(sizes: expanded, anchor: anchor)
            precondition(layout.icons.count == count && layout.glass.width <= dock.width)
            precondition(normal[1] < normal[0] && expanded[1] == normal[1])
            precondition(abs(layout.icons[2].midX - anchor) < 0.01)
        }
    }

    private static func checkBadgePlacement() {
        for size: CGFloat in [24, 61, 128] {
            let icon = CGRect(x: 2, y: 4, width: size, height: size)
            let flipped = DockBadgeGeometry.frame(in: icon, textWidth: 5, isFlipped: true)
            let upright = DockBadgeGeometry.frame(in: icon, textWidth: 5, isFlipped: false)
            precondition(flipped.minY == icon.minY && upright.maxY == icon.maxY)
            precondition(flipped.maxX == icon.maxX && upright.maxX == icon.maxX)
            precondition(flipped.size == upright.size && flipped.width == flipped.height)
            let longBadge = DockBadgeGeometry.frame(in: icon, textWidth: 100, isFlipped: true)
            precondition(longBadge.width > flipped.width && icon.contains(longBadge))
        }
    }

    private static func checkSubmenuAim() {
        let origin = CGPoint(x: 20, y: 120)
        let destination = CGRect(x: 120, y: 40, width: 170, height: 84)
        let first = CGPoint(x: 50, y: 102)
        let second = CGPoint(x: 85, y: 81)
        let third = CGPoint(x: 110, y: 66)

        var aim = SubmenuAim(from: origin, toward: destination, opensRight: true)
        precondition(aim.protects(first, after: origin, now: 1))
        precondition(aim.protects(second, after: first, now: 1.16))
        precondition(aim.protects(second, after: second, now: 1.24))
        precondition(aim.protects(third, after: second, now: 1.32))
        precondition(!aim.protects(third, after: third, now: 1.55))

        var vertical = SubmenuAim(from: origin, toward: destination, opensRight: true)
        precondition(!vertical.protects(CGPoint(x: origin.x, y: 87), after: origin, now: 2))
        precondition(!vertical.protects(CGPoint(x: origin.x + 2, y: 87), after: origin, now: 2))

        var turned = SubmenuAim(from: origin, toward: destination, opensRight: true)
        precondition(turned.protects(first, after: origin, now: 3))
        precondition(!turned.protects(CGPoint(x: first.x, y: first.y - 3), after: first, now: 3.02))
        precondition(!turned.protects(CGPoint(x: 70, y: 49), after: first, now: 3.04))

        let leftDestination = CGRect(x: -destination.maxX, y: destination.minY,
                                     width: destination.width, height: destination.height)
        let leftOrigin = CGPoint(x: -origin.x, y: origin.y)
        let leftFirst = CGPoint(x: -first.x, y: first.y)
        let leftSecond = CGPoint(x: -second.x, y: second.y)
        var left = SubmenuAim(from: leftOrigin, toward: leftDestination, opensRight: false)
        precondition(left.protects(leftFirst, after: leftOrigin, now: 4))
        precondition(left.protects(leftSecond, after: leftFirst, now: 4.12))
        precondition(!left.protects(leftFirst, after: leftSecond, now: 4.14))

        var slow = SubmenuAim(from: origin, toward: destination, opensRight: true)
        var previous = origin
        for step in 1...6 {
            let point = CGPoint(x: 20 + 10 * step, y: 120 - 6 * step)
            precondition(slow.protects(point, after: previous, now: 5 + Double(step) * 0.17))
            previous = point
        }
        precondition(!slow.protects(CGPoint(x: 90, y: 78), after: previous, now: 6.17))
    }
}
