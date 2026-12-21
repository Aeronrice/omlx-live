import AppKit

@main
struct AppIcon {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: rgb, components: [r,g,b,a])!
        }
        for side in [16,32,128,256,512] {
            for scale in [1,2] {
                let s = side * scale
                let c = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8,
                                  bytesPerRow: s*4, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.scaleBy(x: CGFloat(s) / 1024, y: CGFloat(s) / 1024)
                let plate = CGPath(roundedRect: CGRect(x: 88, y: 88, width: 848, height: 848),
                                   cornerWidth: 194, cornerHeight: 194, transform: nil)
                c.saveGState()
                c.setShadow(offset: CGSize(width: 0, height: -16), blur: 26, color: color(0.02,0.07,0.12,0.3))
                c.setFillColor(color(0.05,0.12,0.2))
                c.addPath(plate)
                c.fillPath()
                c.restoreGState()
                c.addPath(plate)
                c.clip()
                let back = CGGradient(colorsSpace: rgb, colors: [color(0.08,0.25,0.33),color(0.035,0.10,0.17),color(0.07,0.10,0.21)] as CFArray, locations: [0,0.6,1])!
                c.drawLinearGradient(back, start: CGPoint(x: 160, y: 910), end: CGPoint(x: 815,y: 80), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                let glow = CGGradient(colorsSpace: rgb, colors: [color(0,0.9,0.72,0.35),color(0,0.5,0.57,0)] as CFArray, locations: nil)!
                c.drawRadialGradient(glow, startCenter: CGPoint(x: 220, y: 910), startRadius: 0, endCenter: CGPoint(x: 220, y: 910), endRadius: 700, options: [])
                c.setStrokeColor(color(0.82,1,1,0.20))
                c.setLineWidth(8)
                c.addPath(plate)
                c.strokePath()
                let rect = CGRect(x: 161, y: 206, width: 702, height: 612)
                if s >= 64 {
                    c.saveGState()
                    c.setShadow(offset: .zero, blur: 55, color: color(0.1,1,0.81,0.4))
                    LiveLogo.draw(in: c, rect: rect, width: 2.9, color: color(0.15,0.9,0.85))
                    c.restoreGState()
                }
                c.saveGState()
                c.translateBy(x: rect.minX, y: rect.minY)
                c.scaleBy(x: rect.width / 24, y: rect.height / 20)
                c.setLineWidth(s < 64 ? 3.05 : 2.85)
                c.setLineCap(.round)
                c.addPath(LiveLogo.path())
                c.replacePathWithStrokedPath()
                c.clip()
                let pulse = CGGradient(colorsSpace: rgb, colors: [color(0.96,1,1), color(0.39,1,0.83),color(0.31,0.79,1)] as CFArray, locations: [0.08,0.57,1])!
                c.drawLinearGradient(pulse, start: CGPoint(x: 3, y: 13), end: CGPoint(x: 24, y: 7), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                c.restoreGState()
                let data = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
                let suffix = scale == 2 ? "@2x" : ""
                try data.write(to: folder.appendingPathComponent("icon_\(side)x\(side)\(suffix).png"))
            }
        }
    }
}
