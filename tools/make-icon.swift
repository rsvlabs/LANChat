// Draws the app icon and writes it as an .iconset folder.
// Run through tools/make-icon.sh.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 0xff) / 255, CGFloat(hex >> 8 & 0xff) / 255,
                                            CGFloat(hex & 0xff) / 255, alpha])!
}

/// A rounded speech bubble with a tail at the bottom left or bottom right.
func bubble(_ box: CGRect, tailLeft: Bool) -> CGPath {
    let body = CGPath(roundedRect: box, cornerWidth: box.height * 0.36, cornerHeight: box.height * 0.36, transform: nil)
    let tail = CGMutablePath()
    let x = tailLeft ? box.minX : box.maxX
    let direction: CGFloat = tailLeft ? 1 : -1
    tail.move(to: CGPoint(x: x + direction * 50, y: box.minY + 130))
    tail.addQuadCurve(to: CGPoint(x: x + direction * 22, y: box.minY - 58),
                      control: CGPoint(x: x + direction * 58, y: box.minY + 8))
    tail.addQuadCurve(to: CGPoint(x: x + direction * 190, y: box.minY + 12),
                      control: CGPoint(x: x + direction * 112, y: box.minY - 40))
    tail.closeSubpath()
    return body.union(tail)
}

func gradient(_ context: CGContext, _ path: CGPath, from top: Int, to bottom: Int) {
    let box = path.boundingBox
    context.saveGState()
    context.addPath(path)
    context.clip()
    let colors = [color(top), color(bottom)] as CFArray
    context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!,
                               start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY),
                               options: [])
    context.restoreGState()
}

/// A filled shape that casts a soft shadow.
func shadowed(_ context: CGContext, _ path: CGPath, scale: CGFloat, top: Int, bottom: Int) {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 36 * scale, color: color(0x0B1150, 0.34))
    context.addPath(path)
    context.setFillColor(color(bottom))
    context.fillPath()
    context.restoreGState()
    gradient(context, path, from: top, to: bottom)
}

/// Everything is laid out on a 1024 point canvas, following the macOS icon grid.
func draw(pixels: Int) -> Data {
    let scale = CGFloat(pixels) / 1024
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: scale, y: scale)

    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 186, cornerHeight: 186, transform: nil)
    shadowed(context, tile, scale: scale, top: 0x4FA8FF, bottom: 0x3A36C9)

    // Back bubble: the other person.
    shadowed(context, bubble(CGRect(x: 396, y: 446, width: 390, height: 290), tailLeft: false),
             scale: scale, top: 0xB9DCFF, bottom: 0x93BCFA)
    // Front bubble: you.
    let front = CGRect(x: 232, y: 300, width: 430, height: 316)
    shadowed(context, bubble(front, tailLeft: true), scale: scale, top: 0xFFFFFF, bottom: 0xEDF2FF)

    context.setFillColor(color(0x4650CF))
    for i in -1...1 {
        context.fillEllipse(in: CGRect(x: front.midX + CGFloat(i) * 104 - 34, y: front.midY - 34,
                                       width: 68, height: 68))
    }

    // Online dot.
    let ring = CGPath(ellipseIn: CGRect(x: 704, y: 672, width: 136, height: 136), transform: nil)
    shadowed(context, ring, scale: scale, top: 0xFFFFFF, bottom: 0xFFFFFF)
    gradient(context, CGPath(ellipseIn: CGRect(x: 722, y: 690, width: 100, height: 100), transform: nil),
             from: 0x5BE584, to: 0x1FB954)

    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(pixels: size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(pixels: size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
