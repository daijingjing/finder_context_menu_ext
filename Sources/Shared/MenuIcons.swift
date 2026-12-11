import Cocoa

/// 菜单项图标。
/// Finder 会把菜单项复制一份、并丢掉 template 标记，SF Symbol 于是被画成黑色（深色菜单里看不见），
/// 所以这里按当前外观渲染成一张固定大小的小位图。
func menuIcon(for item: MenuItem, size: NSSize = NSSize(width: 16, height: 16)) -> NSImage? {
    guard let base = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) else { return nil }
    var tint = NSColor.labelColor
    NSApplication.shared.effectiveAppearance.performAsCurrentDrawingAppearance {
        tint = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
    }
    let scale = 2.0
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(origin: .zero, size: size)
    base.draw(in: rect)
    tint.set()
    rect.fill(using: .sourceAtop)
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
}
