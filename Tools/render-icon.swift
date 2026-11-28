// AutoSymlink app icon (Liquid Glass style, macOS 26+).
//
// Usage:
//   swift Tools/render-icon.swift png <light|dark> <output.png>   Flattened preview / .icns source
//   swift Tools/render-icon.swift svg <output-dir>                 Full-canvas layers for Icon Composer
//
// All geometry is defined once on a 1024×1024 canvas (top-left origin, y down) and shared by
// both outputs. The chain is a single filled shape built with path boolean operations, so it
// has real gaps instead of painted ones — this keeps Liquid Glass refraction clean.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let canvas: CGFloat = 1024

// MARK: - Geometry

enum Geometry {
    // Folder
    static let left: CGFloat = 228, right: CGFloat = 796
    static let backTop: CGFloat = 296, shoulder: CGFloat = 336, frontTop: CGFloat = 390, bottom: CGFloat = 742
    static let corner: CGFloat = 40

    static let folderBack: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: left, y: bottom - corner))
        p.addArc(tangent1End: CGPoint(x: left, y: backTop), tangent2End: CGPoint(x: left + 100, y: backTop), radius: corner)
        p.addLine(to: CGPoint(x: 430, y: backTop))
        p.addCurve(to: CGPoint(x: 488, y: shoulder), control1: CGPoint(x: 460, y: backTop), control2: CGPoint(x: 462, y: shoulder))
        p.addArc(tangent1End: CGPoint(x: right, y: shoulder), tangent2End: CGPoint(x: right, y: bottom), radius: corner)
        p.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: left, y: bottom), radius: corner)
        p.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: backTop), radius: corner)
        p.closeSubpath()
        return p
    }()

    static let folderFront = CGPath(
        roundedRect: CGRect(x: left, y: frontTop, width: right - left, height: bottom - frontTop),
        cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Chain: two interlocking links, the second passes over the first at the upper
    // crossing and under it at the lower one.
    static let chain: CGPath = {
        // Proportions chosen so the two crossings sit far enough from the chain axis for the
        // gaps (1.8 × thickness) not to touch it.
        let length: CGFloat = 300, thickness: CGFloat = 36
        let linkW = length * 0.66, linkH = length * 0.37, offset = length * 0.205
        let center = CGPoint(x: 512, y: (frontTop + bottom) / 2 + 2)
        var t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: -.pi / 4)

        func outline(_ dx: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: dx - linkW / 2, y: -linkH / 2, width: linkW, height: linkH),
                   cornerWidth: linkH / 2, cornerHeight: linkH / 2, transform: &t)
        }
        func band(_ p: CGPath, _ w: CGFloat) -> CGPath {
            p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)
        }
        let a = outline(-offset), b = outline(offset)
        let lower = CGPath(rect: CGRect(x: -length, y: 0, width: length * 2, height: length), transform: &t)
        let upper = CGPath(rect: CGRect(x: -length, y: -length, width: length * 2, height: length), transform: &t)
        let gap = thickness * 1.8

        let linkA = band(a, thickness).subtracting(band(b, gap).intersection(upper))
        let linkB = band(b, thickness).subtracting(band(a, gap).intersection(lower))
        return linkA.union(linkB)
    }()
}

// MARK: - Palettes

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

struct Palette {
    let backgroundTop: UInt32, backgroundBottom: UInt32
    let glow: CGFloat
    let backAlpha: (CGFloat, CGFloat), frontAlpha: (CGFloat, CGFloat)
    let chainTop: UInt32, chainBottom: UInt32
    let shadow: CGFloat

    static let light = Palette(backgroundTop: 0x7C8BFF, backgroundBottom: 0x3D33D6, glow: 0.28,
                               backAlpha: (0.42, 0.30), frontAlpha: (0.96, 0.82),
                               chainTop: 0x5B63FF, chainBottom: 0x3A2FD0, shadow: 0.22)
    static let dark = Palette(backgroundTop: 0x30335A, backgroundBottom: 0x0E0F1E, glow: 0.12,
                              backAlpha: (0.22, 0.14), frontAlpha: (0.30, 0.18),
                              chainTop: 0xA3ABFF, chainBottom: 0x7A6BFF, shadow: 0.40)
}

// MARK: - PNG rendering

func renderPNG(_ palette: Palette, to output: String) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: canvas)
    ctx.scaleBy(x: 1, y: -1)

    func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
    }
    func fill(_ path: CGPath, top: CGColor, bottom: CGColor) {
        let box = path.boundingBox
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(gradient([top, bottom]), start: CGPoint(x: box.midX, y: box.minY),
                               end: CGPoint(x: box.midX, y: box.maxY), options: [])
        ctx.restoreGState()
    }
    /// Approximates the system's Liquid Glass edge: a specular rim, bright at the top-left.
    func specular(_ path: CGPath, width: CGFloat, strength: CGFloat) {
        let box = path.boundingBox
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.drawLinearGradient(gradient([rgb(0xFFFFFF, strength), rgb(0xFFFFFF, strength * 0.15), rgb(0xFFFFFF, strength * 0.45)],
                                        [0, 0.55, 1]),
                               start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), options: [])
        ctx.restoreGState()
    }
    /// Draws only the shadow of `path` (the shape itself is cleared), like the system's layer shadows.
    func softShadow(_ path: CGPath, blur: CGFloat, y: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -y), blur: blur, color: rgb(0x0A0A3A, alpha))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addPath(path); ctx.setFillColor(rgb(0x000000, 1)); ctx.fillPath()
        ctx.addPath(path); ctx.setBlendMode(.clear); ctx.fillPath()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // The system masks icons to this shape; the .icns has to carry it itself.
    let mask = squircle(center: CGPoint(x: 512, y: 512), radius: 412)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: rgb(0x000000, 0.28))
    ctx.addPath(mask); ctx.setFillColor(rgb(palette.backgroundBottom)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(mask); ctx.clip()

    // Background layer
    ctx.drawLinearGradient(gradient([rgb(palette.backgroundTop), rgb(palette.backgroundBottom)]),
                           start: CGPoint(x: 300, y: 100), end: CGPoint(x: 724, y: 924),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.drawRadialGradient(gradient([rgb(0xFFFFFF, palette.glow), rgb(0xFFFFFF, 0)]),
                           startCenter: CGPoint(x: 360, y: 160), startRadius: 0,
                           endCenter: CGPoint(x: 360, y: 160), endRadius: 620, options: [])

    // Folder group (glass)
    let folder = Geometry.folderBack.union(Geometry.folderFront)
    softShadow(folder, blur: 40, y: 18, alpha: palette.shadow)
    fill(Geometry.folderBack, top: rgb(0xFFFFFF, palette.backAlpha.0), bottom: rgb(0xFFFFFF, palette.backAlpha.1))
    specular(Geometry.folderBack, width: 7, strength: 0.75)
    softShadow(Geometry.folderFront, blur: 18, y: -2, alpha: palette.shadow * 0.6)
    fill(Geometry.folderFront, top: rgb(0xFFFFFF, palette.frontAlpha.0), bottom: rgb(0xFFFFFF, palette.frontAlpha.1))
    specular(Geometry.folderFront, width: 7, strength: 0.95)

    // Chain group
    softShadow(Geometry.chain, blur: 14, y: 6, alpha: palette.shadow)
    let box = Geometry.chain.boundingBox
    ctx.saveGState()
    ctx.addPath(Geometry.chain); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(palette.chainTop), rgb(palette.chainBottom)]),
                           start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), options: [])
    ctx.restoreGState()
    specular(Geometry.chain, width: 5, strength: 0.55)

    // Tile rim
    ctx.addPath(mask)
    ctx.setLineWidth(5)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.16))
    ctx.strokePath()
    ctx.restoreGState()

    let image = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: output) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

/// Apple-style continuous-corner tile (superellipse, n = 5).
func squircle(center c: CGPoint, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let n: CGFloat = 5, steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let point = CGPoint(x: c.x + r * (ct < 0 ? -1 : 1) * pow(abs(ct), 2 / n),
                            y: c.y + r * (st < 0 ? -1 : 1) * pow(abs(st), 2 / n))
        i == 0 ? path.move(to: point) : path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

// MARK: - SVG layers

func svgPathData(_ path: CGPath) -> String {
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    var d = ""
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: d += "M\(f(p[0].x)) \(f(p[0].y))"
        case .addLineToPoint: d += "L\(f(p[0].x)) \(f(p[0].y))"
        case .addQuadCurveToPoint: d += "Q\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y))"
        case .addCurveToPoint: d += "C\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) \(f(p[2].x)) \(f(p[2].y))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func writeSVGLayers(to dir: String) throws {
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func svg(_ body: String) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
        \(body)
        </svg>

        """
    }
    let light = Palette.light
    func hex(_ v: UInt32) -> String { String(format: "#%06X", v) }
    let layers: [(String, String)] = [
        ("0-background.svg", """
          <defs><linearGradient id="bg" x1="300" y1="100" x2="724" y2="924" gradientUnits="userSpaceOnUse">
            <stop offset="0" stop-color="\(hex(light.backgroundTop))"/><stop offset="1" stop-color="\(hex(light.backgroundBottom))"/>
          </linearGradient></defs>
          <rect width="1024" height="1024" fill="url(#bg)"/>
        """),
        ("1-folder-back.svg", "  <path d=\"\(svgPathData(Geometry.folderBack))\" fill=\"#FFFFFF\" fill-opacity=\"0.4\"/>"),
        ("2-folder-front.svg", "  <path d=\"\(svgPathData(Geometry.folderFront))\" fill=\"#FFFFFF\"/>"),
        ("3-chain.svg", """
          <defs><linearGradient id="chain" x1="350" y1="400" x2="674" y2="724" gradientUnits="userSpaceOnUse">
            <stop offset="0" stop-color="\(hex(light.chainTop))"/><stop offset="1" stop-color="\(hex(light.chainBottom))"/>
          </linearGradient></defs>
          <path d="\(svgPathData(Geometry.chain))" fill="url(#chain)"/>
        """),
    ]
    for (name, body) in layers {
        try svg(body).write(toFile: (dir as NSString).appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}

// MARK: - Main

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "png" where args.count == 4:
    renderPNG(args[2] == "dark" ? .dark : .light, to: args[3])
    print("Wrote \(args[3])")
case "svg" where args.count == 3:
    try writeSVGLayers(to: args[2])
    print("Wrote SVG layers to \(args[2])")
default:
    print("Usage: render-icon.swift png <light|dark> <output.png> | svg <output-dir>")
    exit(1)
}
