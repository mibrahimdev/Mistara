// A picture as premultiplied RGBA bytes, the one form both platforms read pixels from:
// ImageIO/CoreGraphics on macOS, the vendored stb_image on Linux.
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO
#else
import CStbImage
#endif

struct Bitmap {
    let width: Int, height: Int, rgba: [UInt8]
    #if canImport(CoreGraphics)
    /// Kept for the window, which draws the picture itself.
    let cgImage: CGImage
    #endif

    /// The picture at `path`, cut to `cropWidth` x `cropHeight` when the tree says it is smaller than the file.
    init?(path: URL, cropWidth: Int?, cropHeight: Int?) {
        #if canImport(CoreGraphics)
        guard let src = CGImageSourceCreateWithURL(path as CFURL, nil), var img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        if let w = cropWidth, let h = cropHeight, w > 0, h > 0, w <= img.width, h <= img.height, (w, h) != (img.width, img.height) {
            img = img.cropping(to: CGRect(x: 0, y: 0, width: w, height: h)) ?? img
        }
        var raw = [UInt8](repeating: 0, count: img.width * img.height * 4)
        let ok = raw.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).map { $0.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)) } != nil
        }
        guard ok else { return nil }
        (width, height, rgba, cgImage) = (img.width, img.height, raw, img)
        #else
        var w: Int32 = 0, h: Int32 = 0
        guard let data = mistara_stb_load(path.path, &w, &h) else { return nil }
        defer { mistara_stb_free(data) }
        let fullW = Int(w), fullH = Int(h)
        var cw = fullW, ch = fullH
        if let cropWidth, let cropHeight, cropWidth > 0, cropHeight > 0, cropWidth <= fullW, cropHeight <= fullH, (cropWidth, cropHeight) != (fullW, fullH) { (cw, ch) = (cropWidth, cropHeight) }
        var raw = [UInt8](repeating: 0, count: cw * ch * 4)
        raw.withUnsafeMutableBufferPointer { dst in
            let rawDst = UnsafeMutableRawPointer(dst.baseAddress!)
            for y in 0..<ch {
                rawDst.advanced(by: y * cw * 4).copyMemory(from: UnsafeRawPointer(data.advanced(by: y * fullW * 4)), byteCount: cw * 4)
            }
        }
        (width, height, rgba) = (cw, ch, raw)
        #endif
    }
}
