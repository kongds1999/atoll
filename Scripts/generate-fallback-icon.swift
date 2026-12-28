import AppKit

let size: CGFloat = 512
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

func squircle(in rect: NSRect, n: CGFloat = 5) -> NSBezierPath {
    let path = NSBezierPath()
    let cx = rect.midX
    let cy = rect.midY
    let a = rect.width / 2
    let b = rect.height / 2
    let steps = 240
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * .pi * 2
        let ct = cos(t)
        let st = sin(t)
        let x = cx + a * copysign(pow(abs(ct), 2 / n), ct)
        let y = cy + b * copysign(pow(abs(st), 2 / n), st)
        if i == 0 {
            path.move(to: NSPoint(x: x, y: y))
        } else {
            path.line(to: NSPoint(x: x, y: y))
        }
    }
    path.close()
    return path
}

let tile = NSRect(x: 36, y: 36, width: 440, height: 440)
let body = squircle(in: tile)
NSGradient(colors: [
    NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.97, alpha: 1),
    NSColor(calibratedRed: 0.80, green: 0.82, blue: 0.86, alpha: 1)
])?.draw(in: body, angle: -90)

NSGraphicsContext.saveGraphicsState()
body.addClip()
NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.62),
    NSColor.white.withAlphaComponent(0.0)
])?.draw(in: NSRect(x: 36, y: 248, width: 440, height: 228), angle: -90)
NSGraphicsContext.restoreGraphicsState()

NSColor.black.withAlphaComponent(0.07).setStroke()
body.lineWidth = 2
body.stroke()

let ink = NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.23, alpha: 1)
ink.setFill()
NSBezierPath(ovalIn: NSRect(x: 198, y: 274, width: 116, height: 116)).fill()
NSBezierPath(roundedRect: NSRect(x: 150, y: 128, width: 212, height: 124), xRadius: 62, yRadius: 62).fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("failed to render fallback icon\n", stderr)
    exit(1)
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try png.write(to: out)
