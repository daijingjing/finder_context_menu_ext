import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 目标尺寸约束：最大/最小宽高都可以留空。
struct ResizeOptions: Equatable {
    var maxWidth: Int?
    var maxHeight: Int?
    var minWidth: Int?
    var minHeight: Int?

    var isEmpty: Bool {
        [maxWidth, maxHeight, minWidth, minHeight].allSatisfy { ($0 ?? 0) <= 0 }
    }
}

struct ResizePlan {
    let sourceSize: CGSize
    let targetSize: CGSize
    let scale: Double
    /// 最小尺寸与最大尺寸互相矛盾（以最大限制为准）。
    let conflict: Bool

    var changed: Bool { targetSize.width != sourceSize.width || targetSize.height != sourceSize.height }
}

enum ResizeError: LocalizedError {
    case noConstraint
    case unreadable(String)
    case unsupported(String)
    case tooLarge(Int, Int)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .noConstraint:
            return "请至少填写一个宽度或高度。"
        case .unreadable(let name):
            return "读不出图片内容：\(name)"
        case .unsupported(let name):
            return "这个图片格式无法处理：\(name)"
        case .tooLarge(let w, let h):
            return "目标尺寸 \(w)×\(h) 太大，已放弃。"
        case .writeFailed(let name):
            return "写入失败（没有权限或磁盘已满）：\(name)"
        }
    }
}

private let maxTargetDimension = 20000
private let maxTargetPixels = 200_000_000.0

/// 按比例算目标尺寸：默认保持原样，超出最大限制就缩，小于最小限制才放。
func makeResizePlan(source: CGSize, options: ResizeOptions) throws -> ResizePlan {
    let w = Double(source.width), h = Double(source.height)
    guard w > 0, h > 0 else { throw ResizeError.unreadable("尺寸为 0") }
    guard !options.isEmpty else { throw ResizeError.noConstraint }

    var upper = Double.infinity
    if let mw = options.maxWidth, mw > 0 { upper = min(upper, Double(mw) / w) }
    if let mh = options.maxHeight, mh > 0 { upper = min(upper, Double(mh) / h) }

    var lower = 0.0
    if let mw = options.minWidth, mw > 0 { lower = max(lower, Double(mw) / w) }
    if let mh = options.minHeight, mh > 0 { lower = max(lower, Double(mh) / h) }

    let conflict = lower > upper
    let scale = conflict ? upper : min(max(1.0, lower), upper)
    guard scale > 0, scale.isFinite else { throw ResizeError.noConstraint }

    let targetWidth = max(1, Int((w * scale).rounded()))
    let targetHeight = max(1, Int((h * scale).rounded()))
    if targetWidth > maxTargetDimension || targetHeight > maxTargetDimension
        || Double(targetWidth) * Double(targetHeight) > maxTargetPixels {
        throw ResizeError.tooLarge(targetWidth, targetHeight)
    }

    return ResizePlan(sourceSize: CGSize(width: w, height: h),
                      targetSize: CGSize(width: targetWidth, height: targetHeight),
                      scale: scale,
                      conflict: conflict)
}

// MARK: - 读图片信息

/// 只读文件头拿像素尺寸（EXIF 方向已经换算成“看起来”的宽高）。
func imagePixelSize(of url: URL) -> CGSize? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
          let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
    let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    let rotated = orientation >= 5 && orientation <= 8
    return rotated ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
}

func isImageFile(_ url: URL) -> Bool {
    if let type = UTType(filenameExtension: url.pathExtension) { return type.conforms(to: .image) }
    return false
}

// MARK: - 缩放

/// 按约束缩放一张图片。keepOriginal 时另存副本并返回新路径；否则原子替换原文件。
func resizeImage(at url: URL, options: ResizeOptions, keepOriginal: Bool) throws -> (output: URL, plan: ResizePlan) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
        throw ResizeError.unreadable(url.lastPathComponent)
    }
    guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let pixelWidth = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
          let pixelHeight = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else {
        throw ResizeError.unreadable(url.lastPathComponent)
    }
    let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    let rotated = orientation >= 5 && orientation <= 8
    let displaySize = rotated ? CGSize(width: pixelHeight, height: pixelWidth)
                              : CGSize(width: pixelWidth, height: pixelHeight)
    let plan = try makeResizePlan(source: displaySize, options: options)

    let width = Int(plan.targetSize.width), height = Int(plan.targetSize.height)

    // 图片本来就在范围内：不动文件，直接把原路径还回去。
    if !plan.changed { return (url, plan) }

    // 用缩略图 API 一次搞定解码 + 降采样 + EXIF 方向，再精确重绘到目标尺寸。
    let thumbnailOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
        throw ResizeError.unsupported(url.lastPathComponent)
    }
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw ResizeError.unsupported(url.lastPathComponent)
    }
    context.interpolationQuality = .high
    context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let rendered = context.makeImage() else { throw ResizeError.unsupported(url.lastPathComponent) }

    let outputURL = keepOriginal ? uniqueOutputURL(for: url, size: plan.targetSize) : url
    // 覆盖模式写临时文件再替换，避免读到写了一半的原图。
    let writeURL: URL
    if keepOriginal {
        writeURL = outputURL
    } else {
        writeURL = url.deletingLastPathComponent()
            .appendingPathComponent(".finderhelper-\(UUID().uuidString).\(url.pathExtension)")
    }

    let type = CGImageSourceGetType(source) ?? (UTType.png.identifier as CFString)
    guard let destination = CGImageDestinationCreateWithURL(writeURL as CFURL, type, 1, nil) else {
        throw ResizeError.writeFailed(url.lastPathComponent)
    }
    var outputProperties = props
    outputProperties[kCGImagePropertyOrientation] = 1 // 已经转过来了
    if (type as String) == UTType.jpeg.identifier {
        outputProperties[kCGImageDestinationLossyCompressionQuality] = 0.9
    }
    CGImageDestinationAddImage(destination, rendered, outputProperties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        if !keepOriginal { try? FileManager.default.removeItem(at: writeURL) }
        throw ResizeError.writeFailed(url.lastPathComponent)
    }

    if !keepOriginal {
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: writeURL)
        } catch {
            try? FileManager.default.removeItem(at: writeURL)
            throw ResizeError.writeFailed(url.lastPathComponent)
        }
    }
    return (outputURL, plan)
}

/// 原名-1600x1067.ext，重名就加 “ 2”“ 3”。
private func uniqueOutputURL(for url: URL, size: CGSize) -> URL {
    let directory = url.deletingLastPathComponent()
    let base = url.deletingPathExtension().lastPathComponent
    let ext = url.pathExtension
    let suffix = "\(Int(size.width))x\(Int(size.height))"
    var candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)")
    var index = 2
    while FileManager.default.fileExists(atPath: candidate.path) {
        candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base)-\(suffix) \(index)" : "\(base)-\(suffix) \(index).\(ext)")
        index += 1
    }
    return candidate
}
