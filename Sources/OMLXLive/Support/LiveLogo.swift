import AppKit

enum LiveLogo {
    // Coordinates are expressed in a 24 × 20 square-ended view box, with y pointing up.
    static func path() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 1.4, y: 8.8))
        p.addLine(to: CGPoint(x: 4.45, y: 8.8))
        p.addCurve(to: CGPoint(x: 9.8, y: 17),
                   control1: CGPoint(x: 7.3, y: 8.8), control2: CGPoint(x: 7.15, y: 17))
        p.addCurve(to: CGPoint(x: 13.27, y: 3),
                   control1: CGPoint(x: 12.23, y: 17), control2: CGPoint(x: 10.84, y: 3))
        p.addCurve(to: CGPoint(x: 18.5, y: 11.2),
                   control1: CGPoint(x: 15.75, y: 3), control2: CGPoint(x: 15.76, y: 11.2))
        p.addLine(to: CGPoint(x: 22.6, y: 11.2))
        return p
    }

    static func draw(in ctx: CGContext, rect: CGRect, width: CGFloat, color: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width / 24, y: rect.height / 20)
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(width)
        ctx.addPath(path())
        ctx.strokePath()
        ctx.restoreGState()
    }

    @MainActor static func menuIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: ctx, rect: rect, width: 2.55, color: NSColor.black.cgColor)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "oMLX Live"
        return image
    }
}
