import AppKit

// Gera o ícone do app: placa arredondada com degradê, brilho e um controle de videogame em destaque.
func png(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx

    // Placa no tamanho padrão do macOS (824/1024) com sombra suave
    let box = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let plate = NSBezierPath(roundedRect: box, xRadius: s * 0.18, yRadius: s * 0.18)

    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
    sh.shadowBlurRadius = s * 0.025
    sh.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    sh.set()
    NSColor(red: 0.12, green: 0.08, blue: 0.35, alpha: 1).setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Degradê principal (violeta no alto, azul-noite embaixo)
    NSGradient(colors: [NSColor(red: 0.50, green: 0.30, blue: 1.00, alpha: 1),
                        NSColor(red: 0.27, green: 0.17, blue: 0.80, alpha: 1),
                        NSColor(red: 0.09, green: 0.08, blue: 0.40, alpha: 1)],
               atLocations: [0, 0.5, 1], colorSpace: .deviceRGB)!.draw(in: plate, angle: -90)

    // Brilho radial no canto superior esquerdo + vinheta
    NSGraphicsContext.saveGraphicsState()
    plate.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.30), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: s * 0.33, y: s * 0.80), radius: 0,
              toCenter: NSPoint(x: s * 0.33, y: s * 0.80), radius: s * 0.55, options: [])
    NSGradient(colors: [NSColor(red: 0.2, green: 0.9, blue: 1, alpha: 0.22), NSColor(red: 0.2, green: 0.9, blue: 1, alpha: 0)])!
        .draw(fromCenter: NSPoint(x: s * 0.80, y: s * 0.18), radius: 0,
              toCenter: NSPoint(x: s * 0.80, y: s * 0.18), radius: s * 0.45, options: [])
    NSGraphicsContext.restoreGraphicsState()

    // Controle desenhado à mão (vetor próprio — sem símbolos da Apple, para poder publicar o ícone).
    func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: s * x, y: s * y) }
    func rounded(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, angle: CGFloat = 0) -> NSBezierPath {
        let p = NSBezierPath(roundedRect: NSRect(x: -s * w / 2, y: -s * h / 2, width: s * w, height: s * h),
                             xRadius: s * min(w, h) / 2, yRadius: s * min(w, h) / 2)
        let t = NSAffineTransform()
        t.translateX(by: s * cx, yBy: s * cy)
        t.rotate(byDegrees: angle)
        p.transform(using: t as AffineTransform)
        return p
    }
    let body = NSBezierPath()
    body.windingRule = .nonZero
    body.append(rounded(0.50, 0.545, 0.50, 0.25))          // corpo central
    body.append(rounded(0.325, 0.44, 0.17, 0.31, angle: 14))   // cabo esquerdo
    body.append(rounded(0.675, 0.44, 0.17, 0.31, angle: -14))  // cabo direito

    NSGraphicsContext.saveGraphicsState()
    let sh2 = NSShadow()
    sh2.shadowColor = NSColor(red: 0.05, green: 0.02, blue: 0.3, alpha: 0.55)
    sh2.shadowBlurRadius = s * 0.03
    sh2.shadowOffset = NSSize(width: 0, height: -s * 0.018)
    sh2.set()
    NSColor.white.setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    NSGradient(colors: [NSColor.white, NSColor(red: 0.80, green: 0.76, blue: 1.0, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: s, height: s), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Detalhes: direcional, dois botões e dois analógicos
    let ink = NSColor(red: 0.31, green: 0.20, blue: 0.78, alpha: 1)
    ink.setFill()
    rounded(0.375, 0.565, 0.085, 0.026).fill()
    rounded(0.375, 0.565, 0.026, 0.085).fill()
    for (x, y) in [(0.63, 0.585), (0.675, 0.54)] {
        NSBezierPath(ovalIn: NSRect(x: s * (x - 0.022), y: s * (y - 0.022), width: s * 0.044, height: s * 0.044)).fill()
    }
    ink.withAlphaComponent(0.55).setFill()
    for (x, y) in [(0.42, 0.47), (0.58, 0.47)] {
        NSBezierPath(ovalIn: NSRect(x: s * (x - 0.03), y: s * (y - 0.03), width: s * 0.06, height: s * 0.06)).fill()
    }

    // Filete de luz na borda
    NSColor.white.withAlphaComponent(0.18).setStroke()
    let edge = NSBezierPath(roundedRect: box.insetBy(dx: s * 0.003, dy: s * 0.003), xRadius: s * 0.18, yRadius: s * 0.18)
    edge.lineWidth = max(1, s * 0.004)
    edge.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (n, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! png(px).write(to: URL(fileURLWithPath: "\(dir)/icon_\(n).png"))
}
