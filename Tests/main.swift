import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// 缩放逻辑的自动化测试：不启动 GUI，直接验证算法和真实文件输出。
// 运行: make test

var failureCount = 0
var checkCount = 0

func check(_ condition: Bool, _ message: String) {
    checkCount += 1
    if condition {
        print("  ✅ \(message)")
    } else {
        failureCount += 1
        print("  ❌ \(message)")
    }
}

func size(_ w: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: w, height: h) }
func describe(_ size: CGSize) -> String { "\(Int(size.width))×\(Int(size.height))" }
func plan(_ source: CGSize, _ options: ResizeOptions) -> ResizePlan? {
    try? makeResizePlan(source: source, options: options)
}

// MARK: - 算法

func runTests() throws {
print("== 尺寸算法 ==")

    if let p = plan(size(4000, 3000), ResizeOptions(maxWidth: 1600, maxHeight: 1600)) {
        check(p.targetSize == size(1600, 1200), "4000×3000 限制在 1600 方框内 → \(describe(p.targetSize))（期望 1600×1200）")
        check(p.scale == 0.4, "缩放系数 0.4（实际 \(p.scale)）")
    }

    if let p = plan(size(4000, 3000), ResizeOptions(maxWidth: 800)) {
        check(p.targetSize == size(800, 600), "只限制宽度 800 → \(describe(p.targetSize))（期望 800×600）")
    }

    if let p = plan(size(4000, 3000), ResizeOptions(maxHeight: 600)) {
        check(p.targetSize == size(800, 600), "只限制高度 600 → \(describe(p.targetSize))（期望 800×600）")
    }

    if let p = plan(size(300, 200), ResizeOptions(maxWidth: 1600, maxHeight: 1600)) {
        check(p.targetSize == size(300, 200), "本来就小于上限 → 不放大，保持 \(describe(p.targetSize))")
        check(!p.changed, "标记为“不需要改动”")
    }

    if let p = plan(size(500, 500), ResizeOptions(minWidth: 1000)) {
        check(p.targetSize == size(1000, 1000), "小于最小宽度 1000 → 放大到 \(describe(p.targetSize))")
    }

    if let p = plan(size(2000, 1000), ResizeOptions(maxWidth: 1000, minWidth: 1500)) {
        check(p.conflict, "最小 1500 / 最大 1000 冲突被识别")
        check(p.targetSize == size(1000, 500), "冲突时按最大限制 → \(describe(p.targetSize))")
    }

    if let p = plan(size(1600, 400), ResizeOptions(minHeight: 800)) {
        check(p.targetSize == size(3200, 800), "按高度下限等比放大：1600×400 → \(describe(p.targetSize))（期望 3200×800）")
    }

    if let p = plan(size(4000, 1000), ResizeOptions(minHeight: 800)) {
        check(!p.changed, "已经高于最小高度 → 不动（\(describe(p.targetSize))）")
    }

    check(plan(size(100, 100), ResizeOptions()) == nil, "一个限制都没填 → 报错（noConstraint）")

    // MARK: - 真实文件

    print("== 真实图片 ==")

    let workDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("finderhelper-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: workDirectory) }

    func writeTestImage(_ imageSize: CGSize, to url: URL, type: UTType = .png) throws {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(imageSize.width), height: Int(imageSize.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw NSError(domain: "test", code: 1)
        }
        let colors = [CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1), CGColor(red: 0.9, green: 0.4, blue: 0.2, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero,
                                       end: CGPoint(x: imageSize.width, y: imageSize.height), options: [])
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw NSError(domain: "test", code: 2)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw NSError(domain: "test", code: 3) }
    }

    let original = workDirectory.appendingPathComponent("photo.png")
    try writeTestImage(size(1000, 400), to: original)
    check(imagePixelSize(of: original) == size(1000, 400), "生成的测试图是 1000×400")

    // 1. 保留原图
    let (copyOutput, copyPlan) = try resizeImage(at: original, options: ResizeOptions(maxWidth: 500), keepOriginal: true)
    check(copyPlan.targetSize == size(500, 200), "规划输出 500×200（实际 \(describe(copyPlan.targetSize))）")
    check(copyOutput.lastPathComponent == "photo-500x200.png", "副本文件名 = \(copyOutput.lastPathComponent)")
    check(imagePixelSize(of: copyOutput) == size(500, 200), "副本实际像素 = \(describe(imagePixelSize(of: copyOutput) ?? .zero))")
    check(imagePixelSize(of: original) == size(1000, 400), "原图没有被改动")

    // 2. 重名自动编号
    let (secondOutput, _) = try resizeImage(at: original, options: ResizeOptions(maxWidth: 500), keepOriginal: true)
    check(secondOutput.lastPathComponent == "photo-500x200 2.png", "重名自动编号 = \(secondOutput.lastPathComponent)")

    // 3. 无需改动时不动文件
    let before = try FileManager.default.attributesOfItem(atPath: original.path)[.modificationDate] as? Date
    let (noopOutput, noopPlan) = try resizeImage(at: original, options: ResizeOptions(maxWidth: 5000), keepOriginal: true)
    let after = try FileManager.default.attributesOfItem(atPath: original.path)[.modificationDate] as? Date
    check(!noopPlan.changed && noopOutput == original && before == after, "图片在上限内时原样返回、不写文件")

    // 4. 覆盖模式
    let (overwritten, _) = try resizeImage(at: original, options: ResizeOptions(maxHeight: 100), keepOriginal: false)
    check(overwritten == original, "覆盖模式返回原路径")
    check(imagePixelSize(of: original) == size(250, 100), "覆盖后原图 = \(describe(imagePixelSize(of: original) ?? .zero))（期望 250×100）")
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: workDirectory.path)
        .filter { $0.hasPrefix(".finderhelper-") }
    check(leftovers.isEmpty, "覆盖模式没留下临时文件")

    // 5. JPEG 走别的编码路径
    let jpeg = workDirectory.appendingPathComponent("shot.jpg")
    try writeTestImage(size(800, 600), to: jpeg, type: .jpeg)
    let (jpegOutput, _) = try resizeImage(at: jpeg, options: ResizeOptions(maxWidth: 400), keepOriginal: true)
    check(jpegOutput.pathExtension == "jpg" && imagePixelSize(of: jpegOutput) == size(400, 300),
          "JPEG 输出 \(jpegOutput.lastPathComponent) = \(describe(imagePixelSize(of: jpegOutput) ?? .zero))")

    // MARK: - 菜单规划

    print("== 菜单规划 ==")

    func names(_ entries: [MenuEntry]) -> [MenuItem] { entries.map(\.item) }
    let photo = URL(fileURLWithPath: "/tmp/a.png")
    let photo2 = URL(fileURLWithPath: "/tmp/b.jpg")
    let pdfFile = URL(fileURLWithPath: "/tmp/c.pdf")
    let dir = URL(fileURLWithPath: "/tmp/some-folder", isDirectory: true)
    let nothingHidden: Set<MenuItem> = []

    check(names(MenuPlanner.entries(selection: [photo], isContainer: false, hidden: nothingHidden))
          == [.copyPath, .resizeImage, .openVSCode, .openPiWeb], "选中 1 张图片 → 四项齐全")
    check(names(MenuPlanner.entries(selection: [photo, photo2], isContainer: false, hidden: nothingHidden))
          == [.copyPath, .resizeImage], "选中 2 张图片 → 不给“打开”项")
    check(names(MenuPlanner.entries(selection: [photo, pdfFile], isContainer: false, hidden: nothingHidden))
          == [.copyPath], "图片 + PDF 混选 → 只剩复制路径")
    check(names(MenuPlanner.entries(selection: [dir], isContainer: false, hidden: nothingHidden))
          == [.copyPath, .openVSCode, .openPiWeb], "选中 1 个文件夹 → 不给缩放")
    check(names(MenuPlanner.entries(selection: [], isContainer: true, hidden: nothingHidden))
          == [.copyPath, .openVSCode, .openPiWeb], "文件夹空白处右键 → 三项")
    check(MenuPlanner.entries(selection: [], isContainer: true, hidden: nothingHidden).first?.titleOverride == "Copy Folder Path",
          "空白处右键的复制项文案 = 复制当前文件夹路径")
    check(MenuPlanner.entries(selection: [], isContainer: false, hidden: nothingHidden).isEmpty,
          "既没选中也不是文件夹菜单 → 空")
    check(names(MenuPlanner.entries(selection: [photo], isContainer: false, hidden: [.resizeImage]))
          == [.copyPath, .openVSCode, .openPiWeb], "设置里关掉缩放 → 菜单里就不出现")
    check(MenuPlanner.entries(selection: [photo], isContainer: false, hidden: Set(MenuItem.allCases)).isEmpty,
          "四项全关 → 不显示菜单")
    check(!MenuPlanner.allImages(Array(repeating: photo, count: 300)), "选中 300 项 → 跳过图片判断（不卡 Finder）")
    check(MenuPlanner.allImages([photo, photo]) && MenuPlanner.allImages([photo2]), "png / jpg 都识别为图片")
    check(!MenuPlanner.allImages([photo, pdfFile]), "混了 PDF 就不算图片")
}

// MARK: - 汇总
do {
    try runTests()
} catch {
    print("❌ 意外错误：\(error)")
    exit(1)
}

print("")
if failureCount == 0 {
    print("✅ 全部 \(checkCount) 项通过")
    exit(0)
} else {
    print("❌ \(failureCount)/\(checkCount) 项失败")
    exit(1)
}
