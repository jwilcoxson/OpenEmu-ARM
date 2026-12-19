// Draws the Xbox system's controller artwork, a generic dark gamepad with the Xbox controller's
// layout (two sticks, D-pad, A/B/X/Y, Black and White, Back and Start, analog triggers), the mask
// OpenEmu uses to highlight a control while it is being mapped, and the library icon. It also
// writes Controller-Preferences.plist, whose key positions are these coordinates at half size,
// measured from the bottom left.
// Run: swift OpenEmu/SystemPlugins/Xbox/draw-controller.swift OpenEmu/SystemPlugins/Xbox
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let output = folder.appendingPathComponent("Images.xcassets")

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

    var center: CGPoint { CGPoint(x: path.boundingBox.midX, y: path.boundingBox.midY) }
}

let leftStick = Shape.circle(CGPoint(x: 285, y: 440), 64)
let rightStick = Shape.circle(CGPoint(x: 610, y: 590), 64)
let dpad = Shape.cross(CGPoint(x: 390, y: 590), arm: 50, width: 34)
let buttonY = Shape.circle(CGPoint(x: 720, y: 375), 31)
let buttonX = Shape.circle(CGPoint(x: 660, y: 430), 31)
let buttonB = Shape.circle(CGPoint(x: 780, y: 430), 31)
let buttonA = Shape.circle(CGPoint(x: 720, y: 485), 31)
let buttonWhite = Shape.circle(CGPoint(x: 762, y: 560), 21)
let buttonBlack = Shape.circle(CGPoint(x: 818, y: 528), 21)
let buttonBack = Shape.rect(CGRect(x: 425, y: 455, width: 44, height: 24), 12)
let buttonStart = Shape.rect(CGRect(x: 531, y: 455, width: 44, height: 24), 12)
let leftTrigger = Shape.rect(CGRect(x: 190, y: 262, width: 170, height: 56), 26)
let rightTrigger = Shape.rect(CGRect(x: 640, y: 262, width: 170, height: 56), 26)

let controls = [leftStick, rightStick, dpad, buttonY, buttonX, buttonB, buttonA, buttonWhite, buttonBlack,
                buttonBack, buttonStart, leftTrigger, rightTrigger]

func bodyPath() -> CGPath {
    let top = CGPath(roundedRect: CGRect(x: 140, y: 290, width: 720, height: 330), cornerWidth: 150,
                     cornerHeight: 140, transform: nil)
    let grips = CGMutablePath()
    grips.addEllipse(in: CGRect(x: 130, y: 470, width: 250, height: 320))
    grips.addEllipse(in: CGRect(x: 620, y: 470, width: 250, height: 320))
    return top.union(grips)
}

func bitmap(_ size: Int, _ draw: (CGContext) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    // Top-down 1000x1000 drawing space.
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: CGFloat(size) / 1000, y: -CGFloat(size) / 1000)
    draw(ctx)
    return rep.representation(using: .png, properties: [:])!
}

func label(_ ctx: CGContext, _ text: String, in box: CGRect, size: CGFloat, color fill: UInt32) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: box.midY * 2)
    ctx.scaleBy(x: 1, y: -1)
    let string = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .heavy),
        .foregroundColor: NSColor(cgColor: color(fill))!])
    let line = CTLineCreateWithAttributedString(string)
    let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    ctx.textPosition = CGPoint(x: box.midX - bounds.width / 2 - bounds.minX, y: box.midY - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func render(size: Int, mask: Bool) -> Data {
    bitmap(size) { ctx in
        if mask {
            ctx.setFillColor(color(0xFFFFFF))
            ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
            ctx.setFillColor(color(0x000000))
            for control in controls { ctx.addPath(control.path); ctx.fillPath() }
            return
        }
        // Triggers sit behind the body's top edge.
        ctx.setFillColor(color(0x3A3D42))
        for t in [leftTrigger, rightTrigger] { ctx.addPath(t.path); ctx.fillPath() }

        // Body: dark plastic with a soft shadow and a lighter rim.
        let body = bodyPath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: color(0x000000, 0.4))
        ctx.setFillColor(color(0x2B2E33))
        ctx.addPath(body); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(body); ctx.clip()
        let gradient = CGGradient(colorsSpace: nil, colors: [color(0x50545B), color(0x1E2024)] as CFArray,
                                  locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 500, y: 290), end: CGPoint(x: 500, y: 800), options: [])
        ctx.restoreGState()
        ctx.setStrokeColor(color(0x63676E)); ctx.setLineWidth(3)
        ctx.addPath(body); ctx.strokePath()

        // Centre jewel.
        ctx.setFillColor(color(0x1B1C1F))
        ctx.addPath(Shape.circle(CGPoint(x: 500, y: 370), 42).path); ctx.fillPath()
        ctx.setFillColor(color(0x4CAF3A))
        ctx.addPath(Shape.circle(CGPoint(x: 500, y: 370), 30).path); ctx.fillPath()

        func raised(_ shape: Shape, _ fill: UInt32, _ text: String? = nil, textColor: UInt32 = 0xFFFFFF, size: CGFloat = 30) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: color(0x000000, 0.5))
            ctx.setFillColor(color(fill))
            ctx.addPath(shape.path); ctx.fillPath()
            ctx.restoreGState()
            if let text { label(ctx, text, in: shape.path.boundingBox, size: size, color: textColor) }
        }
        for stick in [leftStick, rightStick] {
            raised(stick, 0x1A1B1E)
            ctx.setStrokeColor(color(0x4A4E55)); ctx.setLineWidth(3)
            for r in [26.0, 44.0] { ctx.addPath(Shape.circle(stick.center, r).path) }
            ctx.strokePath()
        }
        raised(dpad, 0x1A1B1E)
        raised(buttonA, 0x4CAF3A, "A")
        raised(buttonB, 0xD93A30, "B")
        raised(buttonX, 0x2F6FD6, "X")
        raised(buttonY, 0xE8C21E, "Y", textColor: 0x3A2E00)
        raised(buttonWhite, 0xF2F2F2)
        raised(buttonBlack, 0x050505)
        ctx.setStrokeColor(color(0x63676E)); ctx.setLineWidth(2)
        ctx.addPath(buttonBlack.path); ctx.strokePath()
        raised(buttonBack, 0x16171A)
        raised(buttonStart, 0x16171A)
        label(ctx, "BACK", in: buttonBack.path.boundingBox.offsetBy(dx: 0, dy: 30), size: 15, color: 0x9EA2AB)
        label(ctx, "START", in: buttonStart.path.boundingBox.offsetBy(dx: 0, dy: 30), size: 15, color: 0x9EA2AB)
        label(ctx, "LT", in: leftTrigger.path.boundingBox.offsetBy(dx: 0, dy: -8), size: 22, color: 0xB0B4BB)
        label(ctx, "RT", in: rightTrigger.path.boundingBox.offsetBy(dx: 0, dy: -8), size: 22, color: 0xB0B4BB)
    }
}

/// The 16 and 32 point sidebar icon: the controller's silhouette, grey like the other systems' icons.
func icon(size: Int) -> Data {
    bitmap(size) { ctx in
        ctx.translateBy(x: 500, y: 500)
        ctx.scaleBy(x: 1.45, y: 1.45)
        ctx.translateBy(x: -500, y: -545)
        ctx.setFillColor(color(0x5C6068))
        ctx.addPath(bodyPath()); ctx.fillPath()
        ctx.setStrokeColor(color(0x2B2E33)); ctx.setLineWidth(28)
        ctx.addPath(bodyPath()); ctx.strokePath()
        ctx.setBlendMode(.clear)
        for control in [leftStick, rightStick, buttonA, buttonB, buttonX, buttonY] {
            ctx.addPath(Shape.circle(control.center, 22).path)
        }
        ctx.addPath(Shape.cross(dpad.center, arm: 44, width: 22).path)
        ctx.fillPath()
    }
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
try write("controller_xbox", [("1x", render(size: 500, mask: false)), ("2x", render(size: 1000, mask: false))])
try write("controller_xbox_mask", [("1x", render(size: 500, mask: true)), ("2x", render(size: 1000, mask: true))])
try write("xbox_library", [("1x", icon(size: 16)), ("2x", icon(size: 32))])

// Key positions: half size, from the bottom left.
func position(_ shape: Shape) -> String {
    let c = shape.center
    return "{\(Int((c.x / 2).rounded())), \(Int(((1000 - c.y) / 2).rounded()))}"
}
var positions: [String: String] = [:]
let dpadCenter = dpad.center
for (name, dx, dy) in [("Up", 0.0, -34.0), ("Down", 0, 34), ("Left", -34, 0), ("Right", 34, 0)] {
    positions["OEXboxButton\(name)"] = position(.circle(CGPoint(x: dpadCenter.x + dx, y: dpadCenter.y + dy), 1))
    positions["OEXboxLeftAnalog\(name)"] = position(leftStick)
    positions["OEXboxRightAnalog\(name)"] = position(rightStick)
}
for (name, shape) in [("A", buttonA), ("B", buttonB), ("X", buttonX), ("Y", buttonY), ("Black", buttonBlack),
                      ("White", buttonWhite), ("Back", buttonBack), ("Start", buttonStart),
                      ("LeftTrigger", leftTrigger), ("RightTrigger", rightTrigger),
                      ("LeftThumb", leftStick), ("RightThumb", rightStick)] {
    positions["OEXboxButton\(name)"] = position(shape)
}
let preferences: [String: Any] = [
    "OEControllerImageKey": "controller_xbox",
    "OEControllerImageMaskKey": "controller_xbox_mask",
    "OEControllerKeyPositionKey": positions,
]
try PropertyListSerialization.data(fromPropertyList: preferences, format: .xml, options: 0)
    .write(to: folder.appendingPathComponent("Controller-Preferences.plist"))
