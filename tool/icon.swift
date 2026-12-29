import AppKit

// Export the same full-bleed artwork used in Flutter, with a macOS dock mask.
let folder = "macos/Runner/Assets.xcassets/AppIcon.appiconset"
let source = NSImage(contentsOfFile: "assets/cursor.png")!
for size in [16,32,64,128,256,512,1024] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = graphics
    graphics.imageInterpolation = .high
    let ctx = graphics.cgContext
    let scale = CGFloat(size) / 1024
    ctx.scaleBy(x: scale,y: scale)
    let inset: CGFloat = size < 64 ? 64 : 94
    let rect = CGRect(x: inset, y: inset, width: 1024 - inset*2, height: 1024 - inset*2)
    let tile = NSBezierPath(roundedRect: rect, xRadius: rect.width*0.226, yRadius: rect.height*0.226)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0,height: -12*scale), blur: 24*scale,
                  color: NSColor.black.withAlphaComponent(0.24).cgColor)
    NSColor.black.setFill()
    tile.fill()
    ctx.restoreGState()
    tile.addClip()
    source.draw(in: rect)
    tile.lineWidth = 5
    NSColor.white.withAlphaComponent(0.19).setStroke()
    tile.stroke()
    try bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: folder+"/app_icon_\(size).png"))
}
