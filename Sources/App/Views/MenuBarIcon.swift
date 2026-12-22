import AppKit

/// Icona della barra dei menu: il contatore dell'icona dell'app dentro un cerchio.
/// È un'immagine template (un solo colore), così macOS la adatta alla barra chiara o scura.
enum MenuBarIcon {
    enum State { case off, on, limit, problem }

    private static let side: CGFloat = 18
    private static let images: [State: NSImage] = [.off: make(.off), .on: make(.on), .limit: make(.limit), .problem: make(.problem)]

    static func image(_ state: State) -> NSImage { images[state]! }

    /// Disegna in bitmap 1x, 2x e 3x: le parti trasparenti sono "bucate" e non funzionerebbero
    /// disegnando direttamente sulla barra dei menu.
    private static func make(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side))
        for scale in 1...3 {
            let px = Int(side) * scale
            guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            ctx.setFillColor(.black)
            ctx.setStrokeColor(.black)
            draw(state, in: ctx)
            guard let cg = ctx.makeImage() else { continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            rep.size = image.size
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }

    private static func draw(_ state: State, in c: CGContext) {
        if state == .off {
            c.setLineWidth(1.4)
            c.strokeEllipse(in: CGRect(x: 1.7, y: 1.7, width: 14.6, height: 14.6))
            gauge(c, needle: CGPoint(x: 7, y: 10.6))
        } else {
            c.fillEllipse(in: CGRect(x: 1, y: 1, width: 16, height: 16))
            erase(c) { gauge(c, needle: CGPoint(x: 11, y: 10.6)) }
        }
        switch state {
        case .limit:
            erase(c) { line(c, CGPoint(x: 2.6, y: 16.4), CGPoint(x: 16.6, y: 2.4), width: 2.2) }
            line(c, CGPoint(x: 1.4, y: 15.8), CGPoint(x: 15.8, y: 1.4), width: 1.7)
        case .problem:
            let badge = CGRect(x: 10.4, y: 0, width: 7.6, height: 7.6)
            erase(c) { c.fillEllipse(in: badge.insetBy(dx: -1.2, dy: -1.2)) }
            c.fillEllipse(in: badge)
            erase(c) {
                line(c, CGPoint(x: 14.2, y: 5.9), CGPoint(x: 14.2, y: 3.7), width: 1.3)
                c.fillEllipse(in: CGRect(x: 13.5, y: 1.3, width: 1.4, height: 1.4))
            }
        case .off, .on:
            break
        }
    }

    private static func gauge(_ c: CGContext, needle: CGPoint) {
        let center = CGPoint(x: 9, y: 8)
        c.setLineWidth(1.5)
        c.setLineCap(.round)
        c.addArc(center: center, radius: 4.6, startAngle: .pi, endAngle: 0, clockwise: true)
        c.strokePath()
        line(c, center, needle, width: 1.5)
        c.fillEllipse(in: CGRect(x: 7.6, y: 6.6, width: 2.8, height: 2.8))
    }

    private static func line(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat) {
        c.setLineWidth(width)
        c.setLineCap(.round)
        c.move(to: a)
        c.addLine(to: b)
        c.strokePath()
    }

    private static func erase(_ c: CGContext, _ body: () -> Void) {
        c.saveGState()
        c.setBlendMode(.clear)
        body()
        c.restoreGState()
    }
}
