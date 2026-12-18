// Draws the Wii system's controller artwork: a Wii Remote with a Nunchuk, plus the mask OpenEmu uses
// to highlight a control while it is being mapped. The library icon is OpenEmu's own unused
// "Other Assets/Unused console icons/wii_library.png".
// Run: swift OpenEmu/SystemPlugins/Wii/draw-controller.swift OpenEmu/SystemPlugins/Wii/Images.xcassets
// Key positions in Controller-Preferences.plist are these coordinates at half size, measured from the
// bottom left.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// One drawable control: its shape in 1000x1000 top-down coordinates.
enum Shape {
    case circle(CGPoint, CGFloat)
    case rect(CGRect, CGFloat)
    case cross(CGPoint, arm: CGFloat, width: CGFloat)

    var path: CGPath {
        switch self {
        case let .circle(c, r):
            return CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil)
        case let .rect(r, radius):
            return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case let .cross(c, arm, width):
            let p = CGMutablePath()
            p.addRoundedRect(in: CGRect(x: c.x - width / 2, y: c.y - arm, width: width, height: arm * 2),
                             cornerWidth: 6, cornerHeight: 6)
            p.addRoundedRect(in: CGRect(x: c.x - arm, y: c.y - width / 2, width: arm * 2, height: width),
                             cornerWidth: 6, cornerHeight: 6)
            return p
        }
    }
}

// Wii Remote, centred on x = 370.
let remote = CGRect(x: 300, y: 120, width: 140, height: 760)
let dpad = Shape.cross(CGPoint(x: 370, y: 270), arm: 52, width: 34)
let buttonA = Shape.circle(CGPoint(x: 370, y: 400), 38)
let triggerB = Shape.rect(CGRect(x: 432, y: 372, width: 34, height: 96), 17)   // on the underside, peeking out
let minus = Shape.circle(CGPoint(x: 325, y: 520), 15)
let home = Shape.circle(CGPoint(x: 370, y: 520), 19)
let plus = Shape.circle(CGPoint(x: 415, y: 520), 15)
let button1 = Shape.circle(CGPoint(x: 370, y: 690), 27)
let button2 = Shape.circle(CGPoint(x: 370, y: 770), 27)
// Nunchuk, centred on x = 660.
let nunchuk = CGRect(x: 565, y: 280, width: 190, height: 470)
let stick = Shape.circle(CGPoint(x: 660, y: 380), 56)
let buttonC = Shape.rect(CGRect(x: 592, y: 252, width: 56, height: 30), 15)
let buttonZ = Shape.rect(CGRect(x: 662, y: 244, width: 76, height: 42), 16)

let controls = [dpad, buttonA, triggerB, minus, home, plus, button1, button2, stick, buttonC, buttonZ]

func render(size: Int, mask: Bool) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    // Top-down 1000x1000 drawing space.
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: CGFloat(size) / 1000, y: -CGFloat(size) / 1000)

    if mask {
        ctx.setFillColor(color(0xFFFFFF))
        ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
        ctx.setFillColor(color(0x000000))
        for control in controls { ctx.addPath(control.path); ctx.fillPath() }
        return rep.representation(using: .png, properties: [:])!
    }

    // B trigger sits behind the remote's edge.
    ctx.setFillColor(color(0xC9CBD1))
    ctx.addPath(triggerB.path); ctx.fillPath()

    // Bodies: white plastic with a soft shadow and a light rim.
    func body(_ path: CGPath) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: color(0x000000, 0.35))
        ctx.setFillColor(color(0xF4F5F7))
        ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        let gradient = CGGradient(colorsSpace: nil, colors: [color(0xFFFFFF), color(0xDADCE2)] as CFArray,
                                  locations: [0, 1])!
        let box = path.boundingBox
        ctx.drawLinearGradient(gradient, start: CGPoint(x: box.minX, y: box.minY),
                               end: CGPoint(x: box.maxX, y: box.maxY), options: [])
        ctx.restoreGState()
        ctx.setStrokeColor(color(0xB9BCC4))
        ctx.setLineWidth(3)
        ctx.addPath(path); ctx.strokePath()
    }
    // Nunchuk buttons face forward, above its body.
    ctx.setFillColor(color(0xC9CBD1))
    for control in [buttonC, buttonZ] { ctx.addPath(control.path); ctx.fillPath() }
    body(CGPath(roundedRect: remote, cornerWidth: 62, cornerHeight: 62, transform: nil))
    body(CGPath(roundedRect: nunchuk, cornerWidth: 95, cornerHeight: 120, transform: nil))

    // Remote details: power button, speaker, player lights, IR window.
    ctx.setFillColor(color(0xD8DAE0))
    ctx.addPath(Shape.circle(CGPoint(x: 370, y: 170), 13).path); ctx.fillPath()
    ctx.setFillColor(color(0x9EA2AB))
    for row in 0..<3 { for col in 0..<4 {
        ctx.addPath(Shape.circle(CGPoint(x: 349 + CGFloat(col) * 14, y: 596 + CGFloat(row) * 14), 3.5).path)
    } }
    ctx.fillPath()
    ctx.setFillColor(color(0x5FA8E8))
    ctx.addPath(Shape.rect(CGRect(x: 333, y: 846, width: 74, height: 6), 3).path); ctx.fillPath()
    ctx.setFillColor(color(0x2A2A2E))
    ctx.addPath(Shape.rect(CGRect(x: 320, y: 122, width: 100, height: 18), 9).path); ctx.fillPath()

    // Controls.
    func raised(_ shape: Shape, _ fill: UInt32, label: String? = nil, labelColor: UInt32 = 0x5C6068, size: CGFloat = 26) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 5, color: color(0x000000, 0.3))
        ctx.setFillColor(color(fill))
        ctx.addPath(shape.path); ctx.fillPath()
        ctx.restoreGState()
        guard let label else { return }
        let box = shape.path.boundingBox
        ctx.saveGState()
        ctx.translateBy(x: 0, y: box.midY * 2)
        ctx.scaleBy(x: 1, y: -1)
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .bold),
            .foregroundColor: NSColor(cgColor: color(labelColor))!])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        ctx.textPosition = CGPoint(x: box.midX - bounds.width / 2 - bounds.minX,
                                   y: box.midY - bounds.height / 2 - bounds.minY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
    raised(dpad, 0xE4E6EA)
    raised(buttonA, 0xE4E6EA, label: "A", size: 34)
    raised(minus, 0xE4E6EA, label: "–", size: 22)
    raised(home, 0x4A90D9, label: "⌂", labelColor: 0xFFFFFF, size: 24)
    raised(plus, 0xE4E6EA, label: "+", size: 22)
    raised(button1, 0xE4E6EA, label: "1", size: 28)
    raised(button2, 0xE4E6EA, label: "2", size: 28)
    raised(stick, 0xCDD0D6)
    ctx.setStrokeColor(color(0xB3B6BD)); ctx.setLineWidth(3)
    for r in [22.0, 36.0] { ctx.addPath(Shape.circle(CGPoint(x: 660, y: 380), r).path) }
    ctx.strokePath()
    // Labels for the buttons drawn behind the bodies.
    raised(buttonC, 0xC9CBD1, label: "C", size: 18)
    raised(buttonZ, 0xC9CBD1, label: "Z", size: 22)
    raised(triggerB, 0xC9CBD1, label: "B", size: 18)
    return rep.representation(using: .png, properties: [:])!
}

func write(_ name: String, _ images: [(String, Data)]) throws {
    let set = output.appendingPathComponent("\(name).imageset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    var entries: [[String: String]] = []
    for (scale, data) in images {
        let file = scale == "1x" ? "\(name).png" : "\(name)@\(scale).png"
        try data.write(to: set.appendingPathComponent(file))
        entries.append(["filename": file, "idiom": "universal", "scale": scale])
    }
    let json: [String: Any] = ["images": entries, "info": ["author": "xcode", "version": 1]]
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        .write(to: set.appendingPathComponent("Contents.json"))
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try #"{"info":{"author":"xcode","version":1}}"#.data(using: .utf8)!
    .write(to: output.appendingPathComponent("Contents.json"))
try write("controller_wii", [("1x", render(size: 500, mask: false)), ("2x", render(size: 1000, mask: false))])
try write("controller_wii_mask", [("1x", render(size: 500, mask: true)), ("2x", render(size: 1000, mask: true))])
