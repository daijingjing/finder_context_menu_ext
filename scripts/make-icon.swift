// 生成 App 图标：一个「右键菜单」的意象 —— 蓝色圆角方块 + 白色菜单卡片 + 鼠标指针。
// 纯 CoreGraphics，不依赖任何设计工具；尺寸不同、细节不同（小了就只留指针，保证 16px 不糊）。
//
// 用法: swift scripts/make-icon.swift [--preview 目录]
// 产物: Resources/AppIcon.icns
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - 形状

/// 苹果图标网格里常用的圆角方块（100/1024 留白）。
func squircle(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// 经典的鼠标指针（y 向下，单位化坐标，尖端在 0,0）。
func pointerPath(tip: CGPoint, height: CGFloat) -> CGPath {
    let outline: [(CGFloat, CGFloat)] = [
        (0.00, 0.00),  // 尖端
        (0.00, 0.74),  // 左边到底
        (0.20, 0.585), // 收回
        (0.32, 0.94),  // 尾巴左侧
        (0.49, 0.88),  // 尾巴右侧
        (0.375, 0.535), // 回到缺口
        (0.585, 0.535), // 右翼
    ]
    let path = CGMutablePath()
    for (index, point) in outline.enumerated() {
        let p = CGPoint(x: tip.x + point.0 * height, y: tip.y + point.1 * height)
        index == 0 ? path.move(to: p) : path.addLine(to: p)
    }
    path.closeSubpath()
    return path
}

// MARK: - 绘制

func drawArtwork(in ctx: CGContext, compact: Bool) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    // 背景：圆角方块 + 斜向渐变 + 顶部高光
    ctx.saveGState()
    ctx.addPath(squircle(body, radius: 190))
    ctx.clip()
    let background = [CGColor(red: 0.44, green: 0.57, blue: 1.00, alpha: 1),
                      CGColor(red: 0.17, green: 0.25, blue: 0.82, alpha: 1)] as CFArray
    if let gradient = CGGradient(colorsSpace: sRGB, colors: background, locations: [0, 1]) {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 250, y: 120), end: CGPoint(x: 800, y: 900),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    let sheen = [CGColor(red: 1, green: 1, blue: 1, alpha: 0.22),
                 CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray
    if let highlight = CGGradient(colorsSpace: sRGB, colors: sheen, locations: [0, 1]) {
        ctx.drawLinearGradient(highlight, start: CGPoint(x: 512, y: 110), end: CGPoint(x: 512, y: 560),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    ctx.restoreGState()

    if compact {
        // 16/32px：和大图同样的构图（菜单卡片 + 指针），但加粗、去阴影，
        // 否则缩小后只剩一团噪点。
        let card = CGRect(x: 300, y: 168, width: 512, height: 472)
        ctx.addPath(squircle(card, radius: 64))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()

        let widths: [CGFloat] = [344, 280, 216]
        var barY = card.minY + 96
        for (index, width) in widths.enumerated() {
            ctx.addPath(squircle(CGRect(x: card.minX + 76, y: barY, width: width, height: 84), radius: 42))
            ctx.setFillColor(index == 0
                ? CGColor(red: 0.24, green: 0.36, blue: 0.95, alpha: 1)
                : CGColor(red: 0.72, green: 0.76, blue: 0.85, alpha: 1))
            ctx.fillPath()
            barY += 128
        }

        let pointer = pointerPath(tip: CGPoint(x: 196, y: 520), height: 420)
        ctx.addPath(pointer)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()
        ctx.addPath(pointer)
        ctx.setStrokeColor(CGColor(red: 0.10, green: 0.16, blue: 0.42, alpha: 1))
        ctx.setLineWidth(26)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        return
    }

    // 菜单卡片
    let card = CGRect(x: 348, y: 206, width: 464, height: 400)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 42,
                  color: CGColor(red: 0.04, green: 0.08, blue: 0.28, alpha: 0.42))
    ctx.addPath(squircle(card, radius: 46))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.97))
    ctx.fillPath()
    ctx.restoreGState()

    // 菜单项：四条横杠，第一条带强调色（代表“这个 App 加的那一项”）
    let rows: [(width: CGFloat, accent: Bool)] = [
        (312, true), (250, false), (286, false), (186, false),
    ]
    var y = card.minY + 66
    for row in rows {
        let bar = CGRect(x: card.minX + 54, y: y, width: row.width, height: 32)
        ctx.addPath(squircle(bar, radius: 16))
        ctx.setFillColor(row.accent
            ? CGColor(red: 0.24, green: 0.36, blue: 0.95, alpha: 1)
            : CGColor(red: 0.76, green: 0.79, blue: 0.87, alpha: 1))
        ctx.fillPath()
        y += 76
    }

    // 鼠标指针（压在卡片左下角，示意“右键点出来的”）
    let pointer = pointerPath(tip: CGPoint(x: 272, y: 546), height: 300)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 32,
                  color: CGColor(red: 0.04, green: 0.08, blue: 0.28, alpha: 0.45))
    ctx.addPath(pointer)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(pointer)
    ctx.setStrokeColor(CGColor(red: 0.10, green: 0.16, blue: 0.42, alpha: 0.92))
    ctx.setLineWidth(10)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: pixelSize, height: pixelSize,
                              bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    // 翻成 y 向下，然后在 1024 的设计坐标里画
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)
    ctx.scaleBy(x: s / 1024, y: s / 1024)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    drawArtwork(in: ctx, compact: pixelSize <= 32)
    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "icon", code: 1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "icon", code: 2) }
}

// MARK: - 主流程

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    .deletingLastPathComponent()
let fileManager = FileManager.default
let workRoot = fileManager.temporaryDirectory.appendingPathComponent("FinderHelperIcon-\(UUID().uuidString)")
let iconset = workRoot.appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: workRoot) }

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

for variant in variants {
    guard let image = renderIcon(pixelSize: variant.pixels) else {
        FileHandle.standardError.write("渲染失败: \(variant.name)\n".data(using: .utf8)!)
        exit(1)
    }
    try writePNG(image, to: iconset.appendingPathComponent("\(variant.name).png"))
}

// 预览（给眼睛看，不进包里）
if let index = CommandLine.arguments.firstIndex(of: "--preview"), CommandLine.arguments.indices.contains(index + 1) {
    let previewDirectory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? fileManager.createDirectory(at: previewDirectory, withIntermediateDirectories: true)
    for pixels in [1024, 256, 32, 16] {
        if let image = renderIcon(pixelSize: pixels) {
            try writePNG(image, to: previewDirectory.appendingPathComponent("preview-\(pixels).png"))
        }
    }
    print("预览图: \(previewDirectory.path)")
}

let output = root.appendingPathComponent("Resources/AppIcon.icns")
try? fileManager.removeItem(at: output)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil 失败\n".data(using: .utf8)!)
    exit(1)
}
let size = (try? fileManager.attributesOfItem(atPath: output.path))?[.size] as? Int ?? 0
print("✅ \(output.path)（\(size) 字节）")
