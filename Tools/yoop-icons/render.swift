// Renders one of these SVGs to an opaque PNG (app icons may not carry an alpha channel).
// Usage: swift Tools/yoop-icons/render.swift Scores.svg out.png 1024
import AppKit

let args = CommandLine.arguments
guard args.count == 4, let px = Int(args[3]), let image = NSImage(contentsOfFile: args[1]),
      let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("usage: render.swift in.svg out.png size") }
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current?.imageInterpolation = .high
image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: args[2]))
