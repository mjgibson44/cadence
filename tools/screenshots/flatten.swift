import AppKit
// flatten <in.png> <out.png>
// App Store screenshots can't carry transparency, and a Mac window capture
// has it at its rounded corners: lay it on the app's own near-black.
let a = CommandLine.arguments
guard let image = NSImage(contentsOfFile: a[1]),
      let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(1) }
let cg = CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                   bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let rect = CGRect(x: 0, y: 0, width: source.width, height: source.height)
cg.setFillColor(red: 0.067, green: 0.067, blue: 0.075, alpha: 1)
cg.fill(rect)
cg.draw(source, in: rect)
try! NSBitmapImageRep(cgImage: cg.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: a[2]))
