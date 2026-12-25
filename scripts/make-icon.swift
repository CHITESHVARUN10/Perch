// Draws Perch's icon. Usage: swift scripts/make-icon.swift output.png
import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
func pill(_ rect: NSRect) -> NSBezierPath { NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2) }

// Background, on Apple's icon grid.
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(starting: color(0x2B3FA8), ending: color(0x39B8C9))!.draw(in: tile, angle: 70)

// The perch is a slider.
color(0xFFFFFF, 0.32).setFill()
pill(NSRect(x: 220, y: 292, width: 584, height: 48)).fill()
color(0xFFFFFF).setFill()
pill(NSRect(x: 220, y: 292, width: 330, height: 48)).fill()

// Legs
color(0xFFB23E).setStroke()
for x in [468.0, 532.0] {
    let leg = NSBezierPath()
    leg.move(to: point(x, 420)); leg.line(to: point(x, 340))
    leg.lineWidth = 20
    leg.stroke()
}

// Beak
color(0xFFB23E).setFill()
let beak = NSBezierPath()
beak.move(to: point(690, 700)); beak.line(to: point(792, 652)); beak.line(to: point(690, 610)); beak.close()
beak.lineJoinStyle = .round
beak.fill()

// Body
let body = NSBezierPath()
body.move(to: point(226, 470))
body.curve(to: point(480, 660), controlPoint1: point(330, 510), controlPoint2: point(425, 571))
body.curve(to: point(600, 774), controlPoint1: point(520, 725), controlPoint2: point(545, 774))
body.curve(to: point(716, 656), controlPoint1: point(668, 774), controlPoint2: point(716, 722))
body.curve(to: point(500, 392), controlPoint1: point(716, 500), controlPoint2: point(630, 392))
body.curve(to: point(226, 470), controlPoint1: point(400, 392), controlPoint2: point(330, 420))
body.close()
color(0xFFFFFF).setFill()
body.fill()

// Wing
let wing = NSBezierPath()
wing.move(to: point(318, 478))
wing.curve(to: point(560, 610), controlPoint1: point(410, 505), controlPoint2: point(480, 560))
wing.curve(to: point(480, 440), controlPoint1: point(590, 520), controlPoint2: point(550, 450))
wing.curve(to: point(318, 478), controlPoint1: point(420, 432), controlPoint2: point(370, 452))
wing.close()
NSGradient(starting: color(0x2F6DB8), ending: color(0x39B8C9))!.draw(in: wing, angle: 30)

// Eye
color(0x1E2A6B).setFill()
NSBezierPath(ovalIn: NSRect(x: 612, y: 664, width: 40, height: 40)).fill()

try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
