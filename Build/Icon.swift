import AppKit
// Native vector master. A silver hanger inside a frosted eye.
let size = 1024
let pixels = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                       bytesPerRow: 4 * size, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let context = NSGraphicsContext(cgContext: pixels, flipped: false)
NSGraphicsContext.current = context
let bounds = NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))
let ink = NSColor(srgbRed: 0.045, green: 0.055, blue: 0.07, alpha: 1)
let silver = NSColor(srgbRed: 0.42, green: 0.47, blue: 0.51, alpha: 1)
NSGradient(starting: ink, ending: silver)!.draw(in: bounds, angle: 65)
let light = NSColor(white: 1, alpha: 0.22)
let fade = NSColor(white: 1, alpha: 0.0)
NSGradient(starting: light, ending: fade)!.draw(in: NSRect(x: -370, y: 200, width: 1500, height: 1320), relativeCenterPosition: .zero)
let shade = NSShadow()
shade.shadowColor = NSColor(white: 0, alpha: 0.4)
shade.shadowOffset = NSSize(width: 0, height: -15)
shade.shadowBlurRadius = 24
shade.set()
let eye = NSBezierPath()
eye.move(to: NSPoint(x: 112, y: 512))
eye.curve(to: NSPoint(x: 912, y: 512), controlPoint1: NSPoint(x: 360,y: 864), controlPoint2: NSPoint(x: 664,y: 864))
eye.curve(to: NSPoint(x: 112, y: 512), controlPoint1: NSPoint(x: 664,y: 160), controlPoint2: NSPoint(x: 360,y: 160))
eye.close()
NSGradient(starting: NSColor(white: 1, alpha: 0.06), ending: NSColor(white: 1, alpha: 0.25))!.draw(in: eye, angle: 80)
NSColor(white: 1, alpha: 0.91).setStroke()
eye.lineWidth = 38
eye.lineJoinStyle = .round
eye.stroke()
let hanger = NSBezierPath()
hanger.move(to: NSPoint(x: 454, y: 592))
hanger.curve(to: NSPoint(x: 536,y: 540),controlPoint1:NSPoint(x: 451,y: 722),controlPoint2:NSPoint(x: 651,y: 620))
hanger.curve(to: NSPoint(x:512,y:503),controlPoint1:NSPoint(x:516,y:528),controlPoint2:NSPoint(x:512,y:519))
hanger.line(to: NSPoint(x: 298,y: 410))
hanger.line(to: NSPoint(x: 726,y: 410))
hanger.line(to: NSPoint(x: 512,y: 503))
hanger.lineWidth = 38
hanger.lineCapStyle = .round
hanger.lineJoinStyle = .round
NSColor.white.setStroke()
hanger.stroke()
let bitmap = NSBitmapImageRep(cgImage: pixels.makeImage()!)
try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
