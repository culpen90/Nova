import AppKit
let output = URL(fileURLWithPath: CommandLine.arguments[1])
for edge in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = edge * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let square = NSBezierPath(roundedRect: CGRect(x: 98, y: 98, width: 828, height: 828), xRadius: 194, yRadius: 194)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = CGFloat(size) * 0.028
        shadow.shadowOffset = CGSize(width: 0, height: -CGFloat(size) * 0.018)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.set()
        NSColor.white.setFill()
        square.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(red: 0.96, green: 0.98, blue: 1, alpha: 1),
                   ending: NSColor(red: 0.83, green: 0.88, blue: 1, alpha: 1))!.draw(in: square, angle: -75)
        NSColor.white.withAlphaComponent(0.9).setStroke()
        square.lineWidth = 8
        square.stroke()
        let waveform = NSBezierPath()
        for (i,h) in [162, 336, 258, 506, 347, 230, 141].enumerated() {
            let offsets = [-33, 5, -53, 0, -19, 51, 33]
            let r = CGRect(x: 211 + 90 * i, y: 512 - h / 2 + offsets[i], width: 62, height: h)
            waveform.appendRoundedRect(r, xRadius: 31, yRadius: 31)
        }
        NSGradient(colors: [NSColor(red: 0.04, green: 0.74, blue: 0.64, alpha: 1),
                             NSColor(red: 0.23, green: 0.48, blue: 0.97, alpha: 1),
                             NSColor(red: 0.5, green: 0.22, blue: 0.95, alpha: 1)])!.draw(in: waveform, angle: -24)
        context.flushGraphics()
        let file = "icon_\(edge)x\(edge)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: output.appending(path: file))
    }
}
