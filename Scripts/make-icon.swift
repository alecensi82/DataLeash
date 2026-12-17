// Genera l'icona di DataLeash (contatore dei GB) in tutte le dimensioni.
// Uso: swift Scripts/make-icon.swift Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let cs = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
func rad(_ d: CGFloat) -> CGFloat { d * .pi / 180 }

func base(_ ctx: CGContext, _ top: CGColor, _ bottom: CGColor) {
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let sq = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.30))
    ctx.addPath(sq); ctx.setFillColor(bottom); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(sq); ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()
}

func softShadow(_ ctx: CGContext) {
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: CGColor(gray: 0, alpha: 0.22))
}

func arrow(_ ctx: CGContext, x: CGFloat, from y0: CGFloat, to y1: CGFloat, head: CGFloat = 50) {
    let dir: CGFloat = y1 < y0 ? 1 : -1
    ctx.move(to: CGPoint(x: x, y: y0)); ctx.addLine(to: CGPoint(x: x, y: y1))
    ctx.move(to: CGPoint(x: x - head, y: y1 + dir * head * 1.1)); ctx.addLine(to: CGPoint(x: x, y: y1 - dir * 6)); ctx.addLine(to: CGPoint(x: x + head, y: y1 + dir * head * 1.1))
}

// D — Contatore
func iconD(_ ctx: CGContext) {
    base(ctx, rgb(0.17, 0.20, 0.30), rgb(0.06, 0.07, 0.12))
    let c = CGPoint(x: 512, y: 430)
    ctx.setLineWidth(70); ctx.setLineCap(.butt)
    let segs: [(CGFloat, CGFloat, CGColor)] = [(180, 122, rgb(0.25, 0.82, 0.50)), (118, 62, rgb(1.0, 0.78, 0.25)), (58, 0, rgb(0.98, 0.35, 0.30))]
    for (a, b, col) in segs {
        ctx.setStrokeColor(col); ctx.addArc(center: c, radius: 250, startAngle: rad(a), endAngle: rad(b), clockwise: true); ctx.strokePath()
    }
    ctx.saveGState(); softShadow(ctx)
    ctx.setStrokeColor(.white); ctx.setLineWidth(30); ctx.setLineCap(.round)
    ctx.move(to: c); ctx.addLine(to: CGPoint(x: c.x + 215 * cos(rad(68)), y: c.y + 215 * sin(rad(68)))); ctx.strokePath()
    ctx.setFillColor(.white); ctx.addEllipse(in: CGRect(x: c.x - 46, y: c.y - 46, width: 92, height: 92)); ctx.fillPath()
    ctx.restoreGState()
    let text = NSAttributedString(string: "GB", attributes: [.font: NSFont.systemFont(ofSize: 130, weight: .heavy), .foregroundColor: NSColor.white])
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let sz = text.size(); text.draw(at: CGPoint(x: 512 - sz.width / 2, y: 190)); NSGraphicsContext.restoreGraphicsState()
}

func render(_ draw: (CGContext) -> Void, size: Int = 1024) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw(ctx); return ctx.makeImage()!
}

func png(_ img: CGImage, _ path: String) {
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments[1]
for size in [16, 32, 64, 128, 256, 512, 1024] {
    png(render(iconD, size: size), "\(out)/icon_\(size).png")
}
