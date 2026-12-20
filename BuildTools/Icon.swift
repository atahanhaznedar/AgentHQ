// Build the AgentHQ robot mark at each Dock and Finder resolution using vector paths.
import CoreGraphics
import Foundation
import ImageIO

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [
        CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255, alpha
    ])!
}
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: r, cornerHeight: r, transform: nil)
}

func icon(pixels: Int) -> CGImage {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: pixels * 4, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    c.translateBy(x: 0, y: CGFloat(pixels))
    c.scaleBy(x: scale, y: -scale)
    func fill(_ shape: CGPath, _ color: CGColor) {
        c.setFillColor(color)
        c.addPath(shape)
        c.fillPath()
    }
    func gradient(_ shape: CGPath, _ colors: [Int], angled: CGFloat = 0) {
        let bounds = shape.boundingBox
        let paint = CGGradient(colorsSpace: rgb, colors: colors.map { ink($0) } as CFArray, locations: nil)!
        c.saveGState()
        c.addPath(shape)
        c.clip()
        c.drawLinearGradient(paint,
            start: CGPoint(x: bounds.midX - angled, y: bounds.minY),
            end: CGPoint(x: bounds.midX + angled, y: bounds.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    func shadow(_ shape: CGPath, _ color: Int, _ opacity: CGFloat, _ depth: CGFloat, _ blur: CGFloat) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -depth * scale), blur: blur * scale,
                    color: ink(color, alpha: opacity))
        fill(shape, ink(color))
        c.restoreGState()
    }
    let base = CGMutablePath()
    base.move(to: CGPoint(x: 400, y: 100))
    base.addLine(to: CGPoint(x: 624, y: 100))
    base.addCurve(to: CGPoint(x: 924, y: 400), control1: CGPoint(x: 866, y: 100), control2: CGPoint(x: 924, y: 158))
    base.addLine(to: CGPoint(x: 924, y: 624))
    base.addCurve(to: CGPoint(x: 624, y: 924), control1: CGPoint(x: 924, y: 866), control2: CGPoint(x: 866, y: 924))
    base.addLine(to: CGPoint(x: 400, y: 924))
    base.addCurve(to: CGPoint(x: 100, y: 624), control1: CGPoint(x: 158, y: 924), control2: CGPoint(x: 100, y: 866))
    base.addLine(to: CGPoint(x: 100, y: 400))
    base.addCurve(to: CGPoint(x: 400, y: 100), control1: CGPoint(x: 100, y: 158), control2: CGPoint(x: 158, y: 100))
    base.closeSubpath()
    shadow(base, 0x14302d, 0.30, 18, 30)
    gradient(base, [0xffffff, 0xf3fbfc, 0xe0efea], angled: 60)
    c.saveGState()
    c.addPath(base)
    c.clip()
    c.setLineWidth(13)
    c.setStrokeColor(ink(0xffffff, alpha: 0.8))
    c.addPath(base)
    c.strokePath()
    c.restoreGState()

    let ears = box(160, 466, 704, 185, 71)
    shadow(ears, 0x092e2b, 0.20, 14, 14)
    gradient(ears, [0x2cc198, 0x11816a, 0x075f56])
    gradient(box(488, 251, 48, 132, 21), [0x0d705e, 0x105347])
    let antenna = box(451, 177, 122, 122, 61)
    shadow(antenna, 0x145844, 0.18, 10, 10)
    gradient(antenna, [0x4fe9b6, 0x10b383, 0x027e65], angled: 17)
    let head = box(220, 318, 584, 469, 166)
    shadow(head, 0x063a33, 0.32, 25, 30)
    gradient(head, [0x85f6ce, 0x12ab82, 0x00715f])
    gradient(box(225, 325, 574, 444, 161), [0x44e5b3, 0x1aba8e, 0x09a77e], angled: 72)
    gradient(box(273, 384, 478, 338, 127), [0x0b7d67, 0x108570, 0x53e8bb])
    let visor = box(280, 393, 464, 319, 119)
    gradient(visor, [0x174541, 0x082b2b, 0x133a39], angled: 40)
    for x: CGFloat in [418, 606] {
        let eye = box(x - 31, 483, 62, 129, 31)
        shadow(eye, 0x56f7c4, 0.45, 0, 27)
        gradient(eye, [0xf0fffa, 0xacffde])
    }
    return c.makeImage()!
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let file = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        let target = directory.appendingPathComponent(file)
        let sink = CGImageDestinationCreateWithURL(target as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(sink, icon(pixels: size * factor), nil)
        precondition(CGImageDestinationFinalize(sink))
    }
}
