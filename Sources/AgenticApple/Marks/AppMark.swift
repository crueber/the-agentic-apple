import SwiftUI

/// The app's own mark, "Meter Apple": an apple made of four usage meters, the
/// bottom one orange. The geometry mirrors `Resources/AppIcon.svg` (the apple's
/// box is 200 × 196, path strings identical); change both together, then run
/// `swift scripts/make-icon.swift`. No bite, and the leaf grows from the stem,
/// so it never reads as Apple's logo.
enum AppMark {
    static let box = CGSize(width: 200, height: 196)

    static let body = SVGPath.parse("M100,38 C82,22 52,18 32,30 C8,45 0,80 6,110 C12,145 34,180 62,188 C76,192 88,186 100,184 C112,186 124,192 138,188 C166,180 188,145 194,110 C200,80 192,45 168,30 C148,18 118,22 100,38 Z")
    static let leaf = SVGPath.parse("M103,17 C116,2 140,-2 154,4 C144,20 122,27 103,17 Z")
    static let stem: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 100, y: 40))
        p.addLine(to: CGPoint(x: 104, y: 8))
        return p.copy(strokingWithWidth: 10, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }()

    /// The four meters: top edge, height and how full each is.
    static let meters: [(y: CGFloat, height: CGFloat, fill: CGFloat)] = [
        (12, 38, 0.86), (58, 38, 0.52), (104, 38, 0.72), (150, 48, 0.93),
    ]

    static let cream = Color(red: 0xf2 / 255, green: 0xec / 255, blue: 0xe0 / 255)
    static let orange = Color(red: 1, green: 0x9f / 255, blue: 0x0a / 255)
    static let track = Color(red: 0x3a / 255, green: 0x3a / 255, blue: 0x3e / 255)
    static let top = Color(red: 0x2e / 255, green: 0x2e / 255, blue: 0x34 / 255)
    static let bottom = Color(red: 0x12 / 255, green: 0x12 / 255, blue: 0x15 / 255)

    /// Draws the apple into `ctx`, already transformed to the 200 × 196 box.
    /// `fill(i)` and `trackShading` pick the meters' colors; `accent` the stem and leaf.
    static func drawApple(_ ctx: GraphicsContext, fill: (Int) -> GraphicsContext.Shading,
                          trackShading: GraphicsContext.Shading, stemShading: GraphicsContext.Shading,
                          leafShading: GraphicsContext.Shading) {
        var clipped = ctx
        clipped.clip(to: Path(body))
        for (i, m) in meters.enumerated() {
            clipped.fill(Path(CGRect(x: 0, y: m.y, width: box.width, height: m.height)), with: trackShading)
            clipped.fill(Path(CGRect(x: 0, y: m.y, width: box.width * m.fill, height: m.height)), with: fill(i))
        }
        ctx.fill(Path(stem), with: stemShading)
        ctx.fill(Path(leaf), with: leafShading)
    }
}

/// The full-color app icon (squircle and all), drawn as a vector so it shows
/// the same in the bundle, `swift run` and `--render-preview`.
struct AppIconImage: View {
    var size: CGFloat

    var body: some View {
        Canvas { ctx, canvas in
            let s = min(canvas.width, canvas.height)
            let squircle = Path(roundedRect: CGRect(x: 0, y: 0, width: s, height: s),
                                cornerRadius: s * 185 / 824, style: .continuous)
            ctx.fill(squircle, with: .linearGradient(Gradient(colors: [AppMark.top, AppMark.bottom]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: s)))
            ctx.stroke(squircle.strokedPath(StrokeStyle(lineWidth: max(0.5, s * 3 / 824))),
                       with: .color(.white.opacity(0.07)))
            // In the 824 body the apple sits at (152, 162), scaled 2.6.
            var apple = ctx
            let k = s / 824
            apple.translateBy(x: 152 * k, y: 162 * k)
            apple.scaleBy(x: 2.6 * k, y: 2.6 * k)
            AppMark.drawApple(apple,
                              fill: { $0 == AppMark.meters.count - 1 ? .color(AppMark.orange) : .color(AppMark.cream) },
                              trackShading: .color(AppMark.track),
                              stemShading: .color(AppMark.cream),
                              leafShading: .color(AppMark.orange))
        }
        .frame(width: size.rounded(), height: size.rounded())
        .accessibilityLabel(Text(AppInfo.name))
    }
}

/// The apple alone in the inherited foreground, for the menu bar: filled
/// meters solid, their empty part faint. Never tinted.
struct AppGlyph: View {
    var size: CGFloat

    var body: some View {
        Canvas { ctx, canvas in
            let scale = min(canvas.width / AppMark.box.width, canvas.height / AppMark.box.height)
            var apple = ctx
            apple.translateBy(x: (canvas.width - AppMark.box.width * scale) / 2,
                              y: (canvas.height - AppMark.box.height * scale) / 2)
            apple.scaleBy(x: scale, y: scale)
            var faint = apple
            faint.opacity = 0.35
            // Tracks first, faint; then the fills and stem/leaf solid.
            var clipped = faint
            clipped.clip(to: Path(AppMark.body))
            for m in AppMark.meters {
                clipped.fill(Path(CGRect(x: 0, y: m.y, width: AppMark.box.width, height: m.height)), with: .foreground)
            }
            AppMark.drawApple(apple, fill: { _ in .foreground }, trackShading: .color(.clear),
                              stemShading: .foreground, leafShading: .foreground)
        }
        .frame(width: size.rounded(), height: size.rounded())
        .accessibilityLabel(Text(AppInfo.name))
    }
}
