import AppKit
import CoreGraphics

/// Pure geometric representation of a display's top notch area and the
/// collapsed/expanded notch window rects in AppKit global screen coordinates.
public struct NotchGeometry: Equatable, Sendable {
    public let screenFrame: CGRect
    public let hasPhysicalNotch: Bool
    public let hardwareNotchSize: CGSize
    public let collapsedSize: CGSize
    public let expandedSize: CGSize

    public static let defaultExpandedSize = CGSize(width: 540, height: 274)
    public static let wingWidth: CGFloat = 68

    public init(
        screenFrame: CGRect,
        hasPhysicalNotch: Bool,
        hardwareNotchSize: CGSize,
        collapsedSize: CGSize,
        expandedSize: CGSize = NotchGeometry.defaultExpandedSize
    ) {
        self.screenFrame = screenFrame
        self.hasPhysicalNotch = hasPhysicalNotch
        self.hardwareNotchSize = hardwareNotchSize
        self.collapsedSize = collapsedSize
        self.expandedSize = expandedSize
    }

    /// Computes notch geometry from live `NSScreen` safe area and auxiliary regions.
    @MainActor
    public static func from(
        screen: NSScreen,
        hasLeftBadge: Bool = false,
        hasRightBadge: Bool = false,
        expandedSize: CGSize = NotchGeometry.defaultExpandedSize
    ) -> NotchGeometry {
        let safeTop = screen.safeAreaInsets.top
        let leftAux = screen.auxiliaryTopLeftArea
        let rightAux = screen.auxiliaryTopRightArea

        let hasNotch: Bool
        let hwWidth: CGFloat
        let hwHeight: CGFloat

        if safeTop > 0,
           let leftAux,
           let rightAux,
           rightAux.minX > leftAux.maxX {
            hasNotch = true
            hwWidth = max(120, rightAux.minX - leftAux.maxX)
            hwHeight = safeTop
        } else {
            hasNotch = false
            hwWidth = 176
            hwHeight = 30
        }

        let extraLeft: CGFloat = hasLeftBadge ? wingWidth : (hasNotch ? 12 : 16)
        let extraRight: CGFloat = hasRightBadge ? wingWidth : (hasNotch ? 12 : 16)
        let collapsedWidth = hwWidth + extraLeft + extraRight
        let collapsedHeight = max(30, hwHeight + (hasNotch ? 0 : 4))

        return NotchGeometry(
            screenFrame: screen.frame,
            hasPhysicalNotch: hasNotch,
            hardwareNotchSize: CGSize(width: hwWidth, height: hwHeight),
            collapsedSize: CGSize(width: collapsedWidth, height: collapsedHeight),
            expandedSize: expandedSize
        )
    }

    /// Fixed canvas frame for the transparent `NSPanel`, anchored top-center of `screenFrame`.
    public var panelFrame: CGRect {
        let canvasWidth = max(expandedSize.width, collapsedSize.width) + 32
        let canvasHeight = expandedSize.height + 24
        let originX = screenFrame.midX - (canvasWidth / 2)
        let originY = screenFrame.maxY - canvasHeight
        return CGRect(x: originX, y: originY, width: canvasWidth, height: canvasHeight)
    }

    /// Global screen rect occupied by the visible notch when collapsed.
    public var collapsedScreenRect: CGRect {
        let originX = screenFrame.midX - (collapsedSize.width / 2)
        let originY = screenFrame.maxY - collapsedSize.height
        return CGRect(x: originX, y: originY, width: collapsedSize.width, height: collapsedSize.height)
    }

    /// Global screen rect occupied by the visible notch when expanded.
    public var expandedScreenRect: CGRect {
        let originX = screenFrame.midX - (expandedSize.width / 2)
        let originY = screenFrame.maxY - expandedSize.height
        return CGRect(x: originX, y: originY, width: expandedSize.width, height: expandedSize.height)
    }

    /// Slightly forgiving hit target for hover/click activation when collapsed.
    public var collapsedTriggerRect: CGRect {
        collapsedScreenRect.insetBy(dx: -8, dy: -6)
    }
}
