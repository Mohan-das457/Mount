import CoreGraphics
import Testing
@testable import ILandCore

@Suite("Notch Screen Geometry")
struct NotchGeometryTests {
    @Test("Collapsed and expanded rects align top-center on screen frame")
    func topCenterAlignment() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let geom = NotchGeometry(
            screenFrame: screenFrame,
            hasPhysicalNotch: true,
            hardwareNotchSize: CGSize(width: 200, height: 32),
            collapsedSize: CGSize(width: 336, height: 32),
            expandedSize: CGSize(width: 540, height: 274)
        )

        #expect(geom.collapsedScreenRect.midX == screenFrame.midX)
        #expect(geom.collapsedScreenRect.maxY == screenFrame.maxY)
        #expect(geom.expandedScreenRect.midX == screenFrame.midX)
        #expect(geom.expandedScreenRect.maxY == screenFrame.maxY)
        #expect(geom.panelFrame.maxY == screenFrame.maxY)
        #expect(geom.panelFrame.width >= geom.expandedSize.width)
        #expect(geom.collapsedTriggerRect.contains(CGPoint(x: screenFrame.midX, y: screenFrame.maxY - 10)))
    }
}
