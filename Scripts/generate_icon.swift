import AppKit
import CoreGraphics
import Foundation

struct IconSpec {
    let filename: String
    let pixels: Int
}

let specs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pixels: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixels: 32),
    IconSpec(filename: "icon_32x32.png", pixels: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixels: 64),
    IconSpec(filename: "icon_128x128.png", pixels: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixels: 256),
    IconSpec(filename: "icon_256x256.png", pixels: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixels: 512),
    IconSpec(filename: "icon_512x512.png", pixels: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixels: 1024)
]

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

func makeSquirclePath(rect: CGRect, radius: CGFloat) -> CGPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).cgPath
}

extension NSBezierPath {
    var cgPath: CGPath {
        let path = CGMutablePath()
        var points = [CGPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            let type = element(at: i, associatedPoints: &points)
            switch type {
            case .moveTo:
                path.move(to: points[0])
            case .lineTo:
                path.addLine(to: points[0])
            case .curveTo:
                path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .cubicCurveTo:
                path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo:
                path.addQuadCurve(to: points[1], control: points[0])
            case .closePath:
                path.closeSubpath()
            @unknown default:
                break
            }
        }
        return path
    }
}

func drawLaunchpadIcon(size px: Int) -> Data? {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let scale = CGFloat(px) / 1024.0
    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // 1. Base macOS Squircle with Drop Shadow
    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = makeSquirclePath(rect: bodyRect, radius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 36, color: color(0, 0, 0, 0.42))
    ctx.addPath(squircle)
    ctx.setFillColor(color(24, 30, 52))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Rich dark silver/indigo Monterey gradient background
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(48, 60, 96),
            color(26, 33, 58),
            color(16, 20, 36)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )

    // Subtle radial glow in center
    let centerGlow = CGGradient(
        colorsSpace: cs,
        colors: [color(110, 155, 255, 0.30), color(60, 90, 180, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        centerGlow,
        startCenter: CGPoint(x: 512, y: 520),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 520),
        endRadius: 430,
        options: []
    )

    // 2. Classic 3x3 Colorful Launchpad Tiles
    let tileColors: [[(CGColor, CGColor)]] = [
        // Top row
        [(color(255, 95, 110), color(220, 48, 72)), (color(255, 165, 65), color(238, 112, 30)), (color(255, 215, 70), color(236, 168, 25))],
        // Middle row
        [(color(92, 224, 130), color(40, 180, 92)), (color(74, 205, 248), color(32, 148, 226)), (color(104, 142, 255), color(58, 92, 232))],
        // Bottom row
        [(color(178, 120, 255), color(128, 68, 224)), (color(246, 116, 206), color(205, 58, 160)), (color(185, 202, 224), color(132, 150, 178))]
    ]

    let tileSize: CGFloat = 156
    let tileGap: CGFloat = 40
    let totalGridSpan = tileSize * 3 + tileGap * 2
    let startX = 512 - totalGridSpan / 2
    let topY = 512 + totalGridSpan / 2 - tileSize

    for row in 0..<3 {
        for col in 0..<3 {
            let x = startX + CGFloat(col) * (tileSize + tileGap)
            let y = topY - CGFloat(row) * (tileSize + tileGap)
            let tileRect = CGRect(x: x, y: y, width: tileSize, height: tileSize)
            let tilePath = makeSquirclePath(rect: tileRect, radius: 36)

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0, 0, 0, 0.35))
            ctx.addPath(tilePath)
            ctx.setFillColor(tileColors[row][col].0)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(tilePath)
            ctx.clip()
            let tGrad = CGGradient(
                colorsSpace: cs,
                colors: [tileColors[row][col].0, tileColors[row][col].1] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.drawLinearGradient(
                tGrad,
                start: CGPoint(x: x, y: y + tileSize),
                end: CGPoint(x: x, y: y),
                options: []
            )
            // Soft top gloss on each tile
            ctx.setFillColor(color(255, 255, 255, 0.16))
            ctx.fill(CGRect(x: x, y: y + tileSize * 0.55, width: tileSize, height: tileSize * 0.45))
            ctx.restoreGState()
        }
    }

    // Subtle dark vignette behind rocket so rocket pops cleanly
    let rocketBackdrop = CGGradient(
        colorsSpace: cs,
        colors: [color(16, 22, 42, 0.65), color(16, 22, 42, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        rocketBackdrop,
        startCenter: CGPoint(x: 512, y: 500),
        startRadius: 60,
        endCenter: CGPoint(x: 512, y: 500),
        endRadius: 340,
        options: []
    )

    // 3. Classic Silver & Coral Launchpad Rocket (tilted +28 deg for dynamic launch feel)
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: -0.42) // tilted toward top-right

    // Exhaust Flame
    ctx.saveGState()
    let flamePath = CGMutablePath()
    flamePath.move(to: CGPoint(x: -34, y: -158))
    flamePath.addQuadCurve(to: CGPoint(x: 0, y: -305), control: CGPoint(x: -44, y: -240))
    flamePath.addQuadCurve(to: CGPoint(x: 34, y: -158), control: CGPoint(x: 44, y: -240))
    flamePath.closeSubpath()
    ctx.setShadow(offset: .zero, blur: 28, color: color(255, 145, 40, 0.85))
    ctx.addPath(flamePath)
    ctx.clip()
    let flameGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(255, 245, 160), color(255, 145, 35), color(255, 70, 20)] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(
        flameGrad,
        start: CGPoint(x: 0, y: -158),
        end: CGPoint(x: 0, y: -305),
        options: []
    )
    ctx.restoreGState()

    // Left & Right Fins (Coral Red)
    func drawFin(sign: CGFloat) {
        let fin = CGMutablePath()
        fin.move(to: CGPoint(x: sign * 62, y: -55))
        fin.addQuadCurve(to: CGPoint(x: sign * 140, y: -175), control: CGPoint(x: sign * 135, y: -100))
        fin.addQuadCurve(to: CGPoint(x: sign * 66, y: -145), control: CGPoint(x: sign * 105, y: -165))
        fin.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: color(0, 0, 0, 0.35))
        ctx.addPath(fin)
        ctx.setFillColor(color(235, 68, 72))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(fin)
        ctx.clip()
        let finGrad = CGGradient(
            colorsSpace: cs,
            colors: [color(255, 98, 92), color(198, 38, 48)] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(
            finGrad,
            start: CGPoint(x: sign * 60, y: -55),
            end: CGPoint(x: sign * 140, y: -175),
            options: []
        )
        ctx.restoreGState()
    }
    drawFin(sign: -1)
    drawFin(sign: 1)

    // Rocket Nozzle
    let nozzlePath = CGMutablePath()
    nozzlePath.move(to: CGPoint(x: -44, y: -135))
    nozzlePath.addLine(to: CGPoint(x: 44, y: -135))
    nozzlePath.addLine(to: CGPoint(x: 34, y: -168))
    nozzlePath.addLine(to: CGPoint(x: -34, y: -168))
    nozzlePath.closeSubpath()
    ctx.saveGState()
    ctx.addPath(nozzlePath)
    ctx.setFillColor(color(76, 84, 102))
    ctx.fillPath()
    ctx.restoreGState()

    // Rocket Fuselage Body
    let bodyPath = CGMutablePath()
    bodyPath.move(to: CGPoint(x: 0, y: 245))
    bodyPath.addCurve(to: CGPoint(x: 86, y: 40), control1: CGPoint(x: 56, y: 185), control2: CGPoint(x: 86, y: 110))
    bodyPath.addCurve(to: CGPoint(x: 48, y: -140), control1: CGPoint(x: 86, y: -45), control2: CGPoint(x: 68, y: -105))
    bodyPath.addLine(to: CGPoint(x: -48, y: -140))
    bodyPath.addCurve(to: CGPoint(x: -86, y: 40), control1: CGPoint(x: -68, y: -105), control2: CGPoint(x: -86, y: -45))
    bodyPath.addCurve(to: CGPoint(x: 0, y: 245), control1: CGPoint(x: -86, y: 110), control2: CGPoint(x: -56, y: 185))
    bodyPath.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.45))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(242, 245, 250))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()

    // Metallic cylindrical shading across body
    let bodyGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(255, 255, 255),
            color(236, 240, 248),
            color(185, 195, 212)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bodyGrad,
        start: CGPoint(x: -86, y: 20),
        end: CGPoint(x: 86, y: 20),
        options: []
    )

    // Red Nose Cone Tip
    let noseRect = CGRect(x: -100, y: 132, width: 200, height: 120)
    let noseGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(255, 96, 90), color(214, 42, 52)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.saveGState()
    ctx.clip(to: noseRect)
    ctx.drawLinearGradient(
        noseGrad,
        start: CGPoint(x: -70, y: 180),
        end: CGPoint(x: 70, y: 180),
        options: []
    )
    ctx.restoreGState()

    // Subtle collar line below nose cone
    ctx.setFillColor(color(150, 162, 182, 0.45))
    ctx.fill(CGRect(x: -90, y: 129, width: 180, height: 4))
    ctx.restoreGState()

    // Porthole Window Frame
    let winCenter = CGPoint(x: 0, y: 28)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 8, color: color(0, 0, 0, 0.25))
    ctx.setFillColor(color(155, 168, 190))
    ctx.fillEllipse(in: CGRect(x: winCenter.x - 42, y: winCenter.y - 42, width: 84, height: 84))
    ctx.restoreGState()

    // Porthole Glass
    ctx.saveGState()
    let glassRect = CGRect(x: winCenter.x - 31, y: winCenter.y - 31, width: 62, height: 62)
    ctx.addEllipse(in: glassRect)
    ctx.clip()
    let glassGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(115, 220, 255), color(35, 130, 235), color(20, 68, 155)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        glassGrad,
        start: CGPoint(x: winCenter.x - 20, y: winCenter.y + 30),
        end: CGPoint(x: winCenter.x + 20, y: winCenter.y - 30),
        options: []
    )
    // Specular highlight in porthole
    ctx.setFillColor(color(255, 255, 255, 0.48))
    ctx.fillEllipse(in: CGRect(x: winCenter.x - 18, y: winCenter.y + 6, width: 22, height: 14))
    ctx.restoreGState()

    ctx.restoreGState() // end rocket transform

    // Inner squircle highlight border
    ctx.addPath(squircle)
    ctx.setStrokeColor(color(255, 255, 255, 0.24))
    ctx.setLineWidth(4)
    ctx.strokePath()

    ctx.restoreGState() // end squircle clip

    guard let cgImg = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    return rep.representation(using: .png, properties: [:])
}

let args = CommandLine.arguments
let outDirPath = args.count > 1 ? args[1] : "AppIcon.iconset"
let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

for spec in specs {
    guard let data = drawLaunchpadIcon(size: spec.pixels) else {
        fputs("Failed to render \(spec.filename)\n", stderr)
        exit(1)
    }
    let fileURL = outDir.appendingPathComponent(spec.filename)
    try data.write(to: fileURL)
}
print("Generated iconset in \(outDir.path)")
