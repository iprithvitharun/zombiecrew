// Draws the ZombieCrew app icon: a lime terminal window under ZombieMac's purple night sky, with
// a zombie face whose mouth is the prompt (an X eye, a round eye and >_). Design B1 (D41).
//
// Writes an Icon Composer icon, one layer per part, so macOS can light the window as Liquid Glass
// and draw the dark, clear and tinted looks; and a flat PNG on Apple's icon grid for the website.
//
//   swift scripts/make-icon.swift App/Resources/AppIcon.icon ../site/assets/icon.png
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 2 else {
    print("Usage: swift scripts/make-icon.swift App/Resources/AppIcon.icon ../site/assets/icon.png")
    exit(1)
}
let iconFolder = URL(fileURLWithPath: args[0])
let flatFile = URL(fileURLWithPath: args[1])

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A 1024 × 1024 canvas, drawn top-down (y grows downward), the way Icon Composer lays layers out.
func canvas(_ size: Int, _ draw: (CGContext) -> Void) -> Data {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: CGFloat(size) / 1024, y: -CGFloat(size) / 1024)
    draw(context)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

// MARK: The three layers

/// The night sky fills the whole square; the system cuts the icon's shape out of it.
func sky(_ c: CGContext) {
    c.drawLinearGradient(gradient([rgb(0x47307A), rgb(0x2A1A4A), rgb(0x150C26)]),
                         start: CGPoint(x: 512, y: 0), end: CGPoint(x: 512, y: 1024), options: [])
    c.setFillColor(rgb(0xFFFFFF, 0.75))
    for (x, y, d) in [(150.0, 168.0, 10.0), (262, 104, 7), (402, 150, 8), (540, 92, 6), (642, 186, 6),
                      (104, 318, 6), (936, 400, 7), (90, 588, 5), (944, 640, 6), (300, 212, 5)] {
        c.fillEllipse(in: CGRect(x: x, y: y, width: d, height: d))
    }
    // The moon, with a soft glow.
    let moon = CGPoint(x: 826, y: 156)
    for (grow, alpha) in [(54.0, 0.06), (32.0, 0.10), (14.0, 0.16)] {
        c.setFillColor(rgb(0xF6F0D2, alpha))
        c.fillEllipse(in: CGRect(x: moon.x - 54 - grow, y: moon.y - 54 - grow, width: 108 + 2 * grow, height: 108 + 2 * grow))
    }
    c.setFillColor(rgb(0xF6F0D2))
    c.fillEllipse(in: CGRect(x: moon.x - 54, y: moon.y - 54, width: 108, height: 108))
    c.setFillColor(rgb(0xE3DAB0, 0.8))
    c.fillEllipse(in: CGRect(x: moon.x - 26, y: moon.y - 30, width: 24, height: 24))
    c.fillEllipse(in: CGRect(x: moon.x + 10, y: moon.y + 4, width: 15, height: 15))
    // The window's shadow on the ground.
    c.setFillColor(rgb(0x0B0614, 0.45))
    c.fillEllipse(in: CGRect(x: 232, y: 812, width: 560, height: 58))
}

let frame = CGRect(x: 172, y: 252, width: 680, height: 536)
let screen = CGRect(x: 208, y: 338, width: 608, height: 414)

/// The terminal window: a lime frame with three title-bar dots around a dark green screen.
func window(_ c: CGContext) {
    c.saveGState()
    c.addPath(CGPath(roundedRect: frame, cornerWidth: 92, cornerHeight: 92, transform: nil))
    c.clip()
    c.drawLinearGradient(gradient([rgb(0xC6F27E), rgb(0x9FDB52)]),
                         start: CGPoint(x: 512, y: frame.minY), end: CGPoint(x: 512, y: frame.maxY), options: [])
    c.restoreGState()
    for (x, color) in [(246.0, 0xFF5F57), (294, 0xFEBC2E), (342, 0x28C840)] as [(CGFloat, UInt32)] {
        c.setFillColor(rgb(color))
        c.fillEllipse(in: CGRect(x: x - 17, y: 295 - 17, width: 34, height: 34))
    }
    c.setFillColor(rgb(0x17300F))
    c.addPath(CGPath(roundedRect: screen, cornerWidth: 56, cornerHeight: 56, transform: nil))
    c.fillPath()
}

/// The face: an X eye, a round eye, and the prompt >_ for a mouth.
func face(_ c: CGContext) {
    let glow = rgb(0xB8F06A)
    c.setStrokeColor(glow)
    c.setFillColor(glow)
    c.setLineWidth(38)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    // X eye.
    c.move(to: CGPoint(x: 392, y: 426)); c.addLine(to: CGPoint(x: 480, y: 514))
    c.move(to: CGPoint(x: 480, y: 426)); c.addLine(to: CGPoint(x: 392, y: 514))
    c.strokePath()
    // Round eye.
    c.fillEllipse(in: CGRect(x: 550, y: 420, width: 100, height: 100))
    // The prompt: a chevron and an underscore cursor.
    c.move(to: CGPoint(x: 396, y: 590)); c.addLine(to: CGPoint(x: 458, y: 633)); c.addLine(to: CGPoint(x: 396, y: 676))
    c.strokePath()
    c.move(to: CGPoint(x: 500, y: 676)); c.addLine(to: CGPoint(x: 628, y: 676))
    c.strokePath()
}

// MARK: Icon Composer icon

let assets = iconFolder.appending(path: "Assets")
try? FileManager.default.removeItem(at: iconFolder)
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try canvas(1024, sky).write(to: assets.appending(path: "sky.png"))
try canvas(1024, window).write(to: assets.appending(path: "window.png"))
try canvas(1024, face).write(to: assets.appending(path: "face.png"))

// Groups run front to back. The face glows on its own; the window is glass; the sky stays flat.
let manifest = """
{
  "fill" : {
    "solid" : "srgb:0.16471,0.10196,0.29020,1.00000"
  },
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "face.png",
          "name" : "face"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.35
      },
      "translucency" : {
        "enabled" : false,
        "value" : 0
      }
    },
    {
      "layers" : [
        {
          "glass" : true,
          "image-name" : "window.png",
          "name" : "window"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.5
      },
      "translucency" : {
        "enabled" : false,
        "value" : 0
      }
    },
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "sky.png",
          "name" : "sky"
        }
      ],
      "shadow" : {
        "kind" : "none",
        "opacity" : 0
      },
      "translucency" : {
        "enabled" : false,
        "value" : 0
      }
    }
  ],
  "supported-platforms" : {
    "squares" : [
      "macOS"
    ]
  }
}
"""
try manifest.write(to: iconFolder.appending(path: "icon.json"), atomically: true, encoding: .utf8)

// MARK: Flat icon for the website

/// The same drawing inside a squircle on Apple's macOS icon grid: an 824 pt body, centred.
let flat = canvas(1024) { c in
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x000000, 0.3))
    c.setFillColor(rgb(0x160D26))
    c.addPath(shape)
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(shape)
    c.clip()
    c.translateBy(x: 100, y: 100)
    c.scaleBy(x: 824 / 1024, y: 824 / 1024)
    sky(c)
    window(c)
    face(c)
    c.restoreGState()
    // Soft light from the top, like glass.
    c.saveGState()
    c.addPath(shape)
    c.clip()
    c.drawLinearGradient(gradient([rgb(0xFFFFFF, 0.16), rgb(0xFFFFFF, 0)]),
                         start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 512), options: [])
    c.restoreGState()
}
try FileManager.default.createDirectory(at: flatFile.deletingLastPathComponent(), withIntermediateDirectories: true)
try flat.write(to: flatFile)
print("Wrote \(iconFolder.path) and \(flatFile.path)")
