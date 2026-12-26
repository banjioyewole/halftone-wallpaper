import AppKit
import CoreText
import ImageIO
import Metal
import UniformTypeIdentifiers

struct Params {
    var accent: SIMD4<Float>
    var background: SIMD4<Float>
    var levels: SIMD4<Float>
    var size: SIMD2<Float>
    var srcSize: SIMD2<Float>
    var center: SIMD2<Float>
    var gridOffset: SIMD2<Float>
    var zoom: Float
    var cell: Float
    var glyph: Float
    var minBright: Float
    var maxBright: Float
    var brightRange: Float
    var saturation: Float
    var textTop: Float
    var textBase: Float
    var dimTop: Float
    var dimBottom: Float
    var time: Float
    var sweepPeriod: Float
    var sweepWidth: Float
    var sweepStrength: Float
    var sweepAngle: Float
    var glow: Float
    var glowHeight: Float
    var glowTime: Float
    var accentBlur: Float
}

enum RenderError: Error, CustomStringConvertible {
    case noDevice, notFound(String), loadFailed(String), writeFailed(String)
    var description: String {
        switch self {
        case .noDevice: return "no Metal device"
        case .notFound(let p): return """
            no image at \(p)
            Use your own with source=/path/to/image, or put Raycast's cube_prod.heic wallpaper there.
            """
        case .loadFailed(let p): return "could not read image \(p)"
        case .writeFailed(let p): return "could not write \(p)"
        }
    }
}

/// Shared GPU state: pipeline, the source image, and text masks cached per output size.
final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    private(set) var config: Config
    private var sourceURL: URL?
    private var sourceTex: MTLTexture?
    private var masks: [String: TextMask] = [:]
    private var samplers: [[MTLSamplerAddressMode]: MTLSamplerState] = [:]
    struct TextMask { let tex: MTLTexture; let capTop: Float; let baseline: Float }
    static let pixelFormat: MTLPixelFormat = .bgra8Unorm

    init(config: Config, sourceURL: URL) throws {
        precondition(MemoryLayout<Params>.stride == 160, "Params layout mismatch")
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { throw RenderError.noDevice }
        device = dev
        queue = q
        let lib = try dev.makeLibrary(source: shaderSource, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "vmain")
        desc.fragmentFunction = lib.makeFunction(name: "fmain")
        desc.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipeline = try dev.makeRenderPipelineState(descriptor: desc)
        self.config = config
        try update(config: config, sourceURL: sourceURL)
    }

    /// Swap in a new config; reloads the image / text only when they changed.
    func update(config new: Config, sourceURL url: URL) throws {
        if url != sourceURL || sourceTex == nil {
            sourceTex = try loadSource(url)
            sourceURL = url
        }
        let textKeys: (Config) -> [String] = { [$0.text, $0.font, "\($0.fontWeight)", "\($0.textX)", "\($0.textY)", "\($0.textSize)", "\($0.tracking)"] }
        if textKeys(new) != textKeys(config) { masks.removeAll() }
        config = new
    }

    /// Whether the picture changes over time. When it doesn't, one frame lasts until a setting or display changes.
    var isAnimated: Bool {
        let c = config
        return (c.glow > 0 && c.glowSpeed != 0) || (c.sweepPeriod > 0 && c.sweepStrength > 0)
            || c.moveX != 0 || c.moveY != 0
    }

    // MARK: textures

    private func loadSource(_ url: URL) throws -> MTLTexture {
        guard FileManager.default.fileExists(atPath: url.path) else { throw RenderError.notFound(url.path) }
        // Dots only need cell-average colour, so a 4096px thumbnail is plenty even when zoomed and keeps memory low.
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 4096,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { throw RenderError.loadFailed(url.path) }
        let w = img.width, h = img.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return makeMipmapped(.rgba8Unorm, w, h, bytes, bytesPerRow: w * 4)
    }

    private func mask(width w: Int, height h: Int) -> TextMask {
        let key = "\(w)x\(h)"
        if let m = masks[key] { return m }
        let m = makeMask(width: w, height: h)
        masks[key] = m
        return m
    }

    private func makeMask(width w: Int, height h: Int) -> TextMask {
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let size = CGFloat(config.textSize) * CGFloat(h)
        var capTop: CGFloat = 0, baseline: CGFloat = 1
        if !config.text.isEmpty, size > 0 {
            let font: NSFont = (config.font.isEmpty ? nil : NSFont(name: config.font, size: size))
                ?? NSFont.systemFont(ofSize: size, weight: NSFont.Weight(CGFloat(config.fontWeight)))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white,
                .kern: CGFloat(config.tracking) * size,
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: config.text, attributes: attrs))
            let bounds = CTLineGetImageBounds(line, ctx)
            let cx = CGFloat(config.textX) * CGFloat(w)
            let cy = (1 - CGFloat(config.textY)) * CGFloat(h)  // CG origin is bottom-left
            ctx.textPosition = CGPoint(x: cx - bounds.midX, y: cy - bounds.midY)
            CTLineDraw(line, ctx)
            baseline = CGFloat(h) - ctx.textPosition.y  // top-left coordinates
            capTop = baseline - font.capHeight
        }
        return TextMask(tex: makeMipmapped(.r8Unorm, w, h, bytes, bytesPerRow: w, flipped: false),
                        capTop: Float(capTop), baseline: Float(baseline))
    }

    private func makeMipmapped(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int, _ bytes: [UInt8], bytesPerRow: Int, flipped: Bool = false) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        let tex = device.makeTexture(descriptor: d)!
        bytes.withUnsafeBytes { tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: bytesPerRow) }
        let cb = queue.makeCommandBuffer()!
        let blit = cb.makeBlitCommandEncoder()!
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return tex
    }

    /// How the source continues past its edges along one axis. A moving axis always repeats.
    private func addressMode(move: Double) -> MTLSamplerAddressMode {
        switch config.tile {
        case .none: return move == 0 ? .clampToEdge : .repeat
        case .repeat: return .repeat
        case .mirror: return .mirrorRepeat
        }
    }

    private func sourceSampler() -> MTLSamplerState {
        let modes = [addressMode(move: config.moveX), addressMode(move: config.moveY)]
        if let s = samplers[modes] { return s }
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .linear
        d.sAddressMode = modes[0]
        d.tAddressMode = modes[1]
        let s = device.makeSamplerState(descriptor: d)!
        samplers[modes] = s
        return s
    }

    /// How far the source has drifted by `time`, as a fraction of its own width and height.
    /// Wraps every two tiles, the period of a mirrored pair, to keep Float precision on long runs.
    private func drift(time: Double, width: Int, height: Int, src: MTLTexture) -> SIMD2<Float> {
        let w = Double(width), h = Double(height), sw = Double(src.width), sh = Double(src.height)
        let scale = max(w / sw, h / sh) * max(config.zoom, 0.01)  // as in the shader
        let px = time * h / scale
        return SIMD2(Float((config.moveX * px / sw).truncatingRemainder(dividingBy: 2)),
                     Float((config.moveY * px / sh).truncatingRemainder(dividingBy: 2)))
    }

    // MARK: drawing

    func encode(into pass: MTLRenderPassDescriptor, commandBuffer cb: MTLCommandBuffer, width: Int, height: Int, time: Double) {
        let c = config
        let src = sourceTex!
        let fromImage = c.accent == "image"
        let accent = parseHex(fromImage ? "#8C8C8C" : c.accent),  // grey where the image has no colour nearby
            bg = parseHex(c.background)
        let k = Float(height) / 2880  // settings in px are given for a 2880-px-tall screen
        let tm = mask(width: width, height: height)
        var p = Params(
            accent: SIMD4(accent, 1), background: SIMD4(bg, 1), levels: parseLevels(c.levels),
            size: SIMD2(Float(width), Float(height)),
            srcSize: SIMD2(Float(src.width), Float(src.height)),
            center: SIMD2(Float(c.centerX), Float(c.centerY)) - drift(time: time, width: width, height: height, src: src),
            gridOffset: SIMD2(Float(c.gridX), Float(c.gridY)) * k,
            zoom: Float(max(c.zoom, 0.01)),
            cell: max(2, Float(c.cell) * k),
            glyph: Float(min(max(c.glyph, 0.05), 1)),
            minBright: Float(c.minBright), maxBright: Float(c.maxBright), brightRange: Float(c.brightRange),
            saturation: Float(c.saturation),
            textTop: tm.capTop, textBase: tm.baseline,
            dimTop: Float(c.textDimTop), dimBottom: Float(c.textDimBottom),
            time: Float(c.sweepPeriod > 0 ? time.truncatingRemainder(dividingBy: c.sweepPeriod) : 0),
            sweepPeriod: Float(c.sweepPeriod), sweepWidth: Float(c.sweepWidth),
            sweepStrength: Float(c.sweepStrength), sweepAngle: Float(c.sweepAngle * .pi / 180),
            glow: Float(c.glow), glowHeight: Float(c.glowHeight),
            glowTime: Float((time * c.glowSpeed).truncatingRemainder(dividingBy: 512)),
            accentBlur: fromImage ? Float(max(c.accentBlur, 0.01)) : 0)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(bg.x), green: Double(bg.y), blue: Double(bg.z), alpha: 1)
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&p, length: MemoryLayout<Params>.stride, index: 0)
        enc.setFragmentTexture(src, index: 0)
        enc.setFragmentTexture(tm.tex, index: 1)
        enc.setFragmentSamplerState(sourceSampler(), index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// Offscreen render of one frame to a PNG.
    func renderPNG(width: Int, height: Int, time: Double, to url: URL) throws {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let target = device.makeTexture(descriptor: d)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        let cb = queue.makeCommandBuffer()!
        encode(into: pass, commandBuffer: cb, width: width, height: height, time: time)
        cb.commit()
        cb.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let img = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                                decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw RenderError.writeFailed(url.path) }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else { throw RenderError.writeFailed(url.path) }
    }
}
