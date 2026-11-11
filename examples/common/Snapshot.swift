import AppKit
import IOSurface

// Test helper: reads Gecko's compositor surfaces from the view and counts red pixels,
// saving the first matching surface as PNG. Only used when GV_SHOT is set.
func redPixels(in layer: CALayer, savingTo path: String?) -> Int {
    var red = 0
    if let c = layer.contents, CFGetTypeID(c as CFTypeRef) == IOSurfaceGetTypeID() {
        let s = unsafeBitCast(c as AnyObject, to: IOSurfaceRef.self)
        IOSurfaceLock(s, .readOnly, nil)
        defer { IOSurfaceUnlock(s, .readOnly, nil) }
        let w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), bpr = IOSurfaceGetBytesPerRow(s)
        let base = IOSurfaceGetBaseAddress(s).assumingMemoryBound(to: UInt8.self)
        var r = 0
        for y in stride(from: 0, to: h, by: 2) {
            for x in stride(from: 0, to: w, by: 2) {
                let p = base + y * bpr + x * 4  // BGRA
                if p[2] > 150 && p[1] < 80 && p[0] < 80 { r += 1 }
            }
        }
        red += r
        if r > 100, let path,
            let ctx = CGContext(
                data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue),
            let img = ctx.makeImage(),
            let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
        {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
    for sub in layer.sublayers ?? [] { red += redPixels(in: sub, savingTo: path) }
    return red
}

/// Counts red pixels across the view hierarchy's layers (see `redPixels`).
func redPixels(in view: NSView, savingTo path: String?) -> Int {
    var n = view.layer.map { redPixels(in: $0, savingTo: path) } ?? 0
    for sub in view.subviews { n += redPixels(in: sub, savingTo: path) }
    return n
}
