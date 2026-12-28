import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

let rect = NSRect(x: 0, y: 0, width: size, height: size)
NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1).setFill()
NSBezierPath(roundedRect: rect.insetBy(dx: 64, dy: 64), xRadius: 220, yRadius: 220).fill()

NSColor.white.withAlphaComponent(0.92).setFill()
NSBezierPath(roundedRect: NSRect(x: 292, y: 700, width: 440, height: 92), xRadius: 46, yRadius: 46).fill()

NSColor(calibratedRed: 0.20, green: 0.48, blue: 0.96, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 332, y: 728, width: 36, height: 36)).fill()

NSColor.white.withAlphaComponent(0.18).setFill()
for (index, width) in [520, 460, 400].enumerated() {
    let y = 520 - CGFloat(index) * 110
    NSBezierPath(roundedRect: NSRect(x: 252, y: y, width: CGFloat(width), height: 72), xRadius: 20, yRadius: 20).fill()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("failed to render icon\n", stderr)
    exit(1)
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try png.write(to: out)
