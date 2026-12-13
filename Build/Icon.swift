import AppKit
// Native vector master. A gold hanger forms the iris inside a pearl eye.
let size = 1024
let pixels = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                       bytesPerRow: 4 * size, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let context = NSGraphicsContext(cgContext: pixels, flipped: false)
NSGraphicsContext.current = context
let bounds = NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))
let ink = NSColor(srgbRed: 0.16, green: 0.042, blue: 0.18, alpha: 1)
let grape = NSColor(srgbRed: 0.56, green: 0.23, blue: 0.48, alpha: 1)
NSGradient(starting: ink, ending: grape)!.draw(in: bounds, angle: 61)
let eye = NSBezierPath()
eye.move(to: NSPoint(x: 112, y: 512))
eye.curve(to: NSPoint(x: 912, y: 512), controlPoint1: NSPoint(x: 360,y: 864), controlPoint2: NSPoint(x: 664,y: 864))
eye.curve(to: NSPoint(x: 112, y: 512), controlPoint1: NSPoint(x: 664,y: 160), controlPoint2: NSPoint(x: 360,y: 160))
eye.close()
NSColor(srgbRed: 1, green: 0.94, blue: 0.90, alpha: 1).setStroke()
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
NSColor(srgbRed: 1, green: 0.79, blue: 0.57, alpha: 1).setStroke()
hanger.stroke()
let bitmap = NSBitmapImageRep(cgImage: pixels.makeImage()!)
try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
