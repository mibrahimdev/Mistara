// A lightweight handle to a picture. Pixels are decoded as premultiplied RGBA only when a check
// asks for them (so the Mac window does not keep decoded byte buffers for every open frame).
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO
#else
import CStbImage
#endif

struct Bitmap {
    let width: Int, height: Int
    #if canImport(CoreGraphics)
    /// Kept for the window, which draws the picture itself.
    let cgImage: CGImage
    #else
    private let path: URL
    #endif

    /// Reads the picture's dimensions (and CGImage handle on macOS), cut to `cropWidth` x `cropHeight`
    /// when the tree says it is smaller than the file. Does not retain decoded RGBA bytes.
    init?(path: URL, cropWidth: Int?, cropHeight: Int?) {
        #if canImport(CoreGraphics)
        guard let src = CGImageSourceCreateWithURL(path as CFURL, nil), var img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        if let w = cropWidth, let h = cropHeight, w > 0, h > 0, w <= img.width, h <= img.height, (w, h) != (img.width, img.height) {
            img = img.cropping(to: CGRect(x: 0, y: 0, width: w, height: h)) ?? img
        }
        (width, height, cgImage) = (img.width, img.height, img)
        #else
        var w: Int32 = 0, h: Int32 = 0
        guard mistara_stb_info(path.path, &w, &h) != 0, w > 0, h > 0 else { return nil }
        let fullW = Int(w), fullH = Int(h)
        var cw = fullW, ch = fullH
        if let cropWidth, let cropHeight, cropWidth > 0, cropHeight > 0, cropWidth <= fullW, cropHeight <= fullH { (cw, ch) = (cropWidth, cropHeight) }
        (width, height, self.path) = (cw, ch, path)
        #endif
    }

    /// Decodes premultiplied RGBA bytes on demand (4 bytes per pixel, sRGB on macOS).
    func rgba() -> [UInt8]? {
        #if canImport(CoreGraphics)
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        let ok = raw.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue).map { $0.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height)) } != nil
        }
        return ok ? raw : nil
        #else
        var w: Int32 = 0, h: Int32 = 0
        guard let data = mistara_stb_load(path.path, &w, &h) else { return nil }
        defer { mistara_stb_free(data) }
        let fullW = Int(w), fullH = Int(h)
        guard width > 0, height > 0, width <= fullW, height <= fullH else { return nil }
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        raw.withUnsafeMutableBufferPointer { dst in
            let rawDst = UnsafeMutableRawPointer(dst.baseAddress!)
            for y in 0..<height {
                rawDst.advanced(by: y * width * 4).copyMemory(from: UnsafeRawPointer(data.advanced(by: y * fullW * 4)), byteCount: width * 4)
            }
        }
        return raw
        #endif
    }
}
