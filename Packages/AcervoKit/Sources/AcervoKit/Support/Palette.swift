import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Cover image work: downsampling, palette extraction and disk storage.
public enum CoverImage {
    /// Decodes at the requested size without inflating the full bitmap.
    public static func downsample(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return thumbnail(source, maxPixel: maxPixel)
    }

    public static func downsample(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return thumbnail(source, maxPixel: maxPixel)
    }

    private static func thumbnail(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    public static func jpeg(_ image: CGImage, quality: Double = 0.86) -> Data? {
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let out = NSMutableData()
        let type = hasAlpha ? UTType.png : UTType.jpeg
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Up to three representative colors, most present first.
    public static func palette(of image: CGImage) -> [HexColor] {
        let side = 40
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }

        struct Bucket { var r = 0.0, g = 0.0, b = 0.0, weight = 0.0 }
        var buckets: [Int: Bucket] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 128 {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let key = Int(r * 5.99) << 8 | Int(g * 5.99) << 4 | Int(b * 5.99)
            let hsb = HexColor(r: r, g: g, b: b).hsb
            // Vivid pixels speak louder than walls of white or black.
            let w = 0.35 + hsb.s * 1.4 * (hsb.b > 0.2 ? 1 : 0.3)
            var bucket = buckets[key] ?? Bucket()
            bucket.r += r * w; bucket.g += g * w; bucket.b += b * w; bucket.weight += w
            buckets[key] = bucket
        }
        var out: [HexColor] = []
        for b in buckets.values.sorted(by: { $0.weight > $1.weight }) {
            let c = HexColor(r: b.r / b.weight, g: b.g / b.weight, b: b.b / b.weight)
            let distinct = out.allSatisfy { abs($0.r - c.r) + abs($0.g - c.g) + abs($0.b - c.b) > 0.42 }
            if distinct { out.append(c) }
            if out.count == 3 { break }
        }
        return out
    }
}

public struct StoredCover: Sendable {
    public var palette: [HexColor]
    public var aspect: Double
}

public enum CoverStore {
    public static func url(for id: UUID) -> URL { AppGroup.covers.appending(path: id.uuidString + ".img") }
    public static func exists(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: url(for: id).path(percentEncoded: false)) }

    /// Normalizes and writes a cover. Returns what the card needs to draw before the bitmap loads.
    @discardableResult
    public static func save(_ data: Data, for id: UUID, maxPixel: Int = 1400) -> StoredCover? {
        guard let image = CoverImage.downsample(data, maxPixel: maxPixel), image.width >= 24, image.height >= 24,
              let encoded = CoverImage.jpeg(image) else { return nil }
        do { try encoded.write(to: url(for: id), options: .atomic) } catch { return nil }
        return StoredCover(palette: CoverImage.palette(of: image), aspect: Double(image.width) / Double(image.height))
    }

    public static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(for: id)) }

    public static var totalBytes: Int { bytes(in: AppGroup.covers) }

    public static func bytes(in directory: URL) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

public enum ArticleStore {
    static func url(for id: UUID) -> URL { AppGroup.articles.appending(path: id.uuidString + ".json") }

    @discardableResult
    public static func save(_ doc: ReaderDocument, for id: UUID) -> Bool {
        guard let data = try? JSONEncoder.acervo.encode(doc) else { return false }
        return (try? data.write(to: url(for: id), options: .atomic)) != nil
    }

    public static func load(_ id: UUID) -> ReaderDocument? {
        (try? Data(contentsOf: url(for: id))).flatMap { try? JSONDecoder.acervo.decode(ReaderDocument.self, from: $0) }
    }

    public static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(for: id)) }
    public static var totalBytes: Int { CoverStore.bytes(in: AppGroup.articles) }
}
