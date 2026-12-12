import AppKit
import SwiftUI
import AgenticCore

/// The social preview card (Open Graph and GitHub), 1200 × 630: the icon,
/// wordmark, tagline and a tech pill on the left; the real menu bar and panel,
/// drawn from invented data, on the right. `--render-preview` writes it as
/// `social-preview.png`; `docs/images/social-preview.png` is that file.
enum SocialCard {
    static let size = CGSize(width: 1200, height: 630)

    /// Renders at twice the size and scales down, so type and edges stay sharp.
    @MainActor
    static func png() throws -> Data {
        let renderer = ImageRenderer(content: SocialCardView().environment(\.colorScheme, .dark))
        renderer.scale = 2
        var image: CGImage?
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        guard let big = image,
              let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        ctx.interpolationQuality = .high
        ctx.draw(big, in: CGRect(origin: .zero, size: size))
        guard let small = ctx.makeImage(),
              let data = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    /// The fixture, with Claude first and one window in the warning range, so the
    /// panel shows cream meters and one orange one, like the icon.
    static var state: DisplayState {
        var s = PreviewFixture.state
        var list = s.providers
        if let i = list.firstIndex(where: { $0.id == .claude }), list[i].limits.count > 1 {
            list[i].limits[1].percent = 78
        }
        s.providers = list
        s.order = "claude,codex,opencode,grok,openrouter,antigravity"
        return s
    }
}

private struct SocialCardView: View {
    private let cream = Color(red: 0xf2 / 255, green: 0xec / 255, blue: 0xe0 / 255)
    private let orange = Color(red: 1, green: 0x9f / 255, blue: 0x0a / 255)
    private let muted = Color(red: 0.66, green: 0.65, blue: 0.68)

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            screen.offset(x: 572, y: 64)
            copy.padding(.leading, 72).padding(.top, 70)
        }
        .frame(width: SocialCard.size.width, height: SocialCard.size.height, alignment: .topLeading)
        .clipped()
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.085, green: 0.085, blue: 0.10), Color(red: 0.06, green: 0.06, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [orange.opacity(0.16), .clear], center: UnitPoint(x: 0.08, y: 0.12),
                           startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color(red: 0.35, green: 0.40, blue: 0.75).opacity(0.18), .clear],
                           center: UnitPoint(x: 0.82, y: 0.55), startRadius: 0, endRadius: 560)
        }
    }

    /// Left column: icon, wordmark, tagline, pill, address.
    private var copy: some View {
        VStack(alignment: .leading, spacing: 0) {
            AppIconImage(size: 96)
                .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            VStack(alignment: .leading, spacing: -10) {
                Text("The Agentic").foregroundStyle(cream)
                Text("Apple").foregroundStyle(orange)
            }
            .font(.system(size: 76, weight: .bold))
            .tracking(-1.5)
            .padding(.top, 30)
            Text("Every AI agent's limits,\none glance away in your menu bar.")
                .font(.system(size: 25))
                .foregroundStyle(muted)
                .frame(width: 470, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            pill.padding(.top, 30)
            Text("github.com/crueber/the-agentic-apple")
                .font(.system(size: 16, design: .monospaced))
                .foregroundStyle(muted.opacity(0.8))
                .padding(.top, 22)
        }
    }

    private var pill: some View {
        HStack(spacing: 9) {
            ForEach(Array(["macOS 14+", "Swift", "No dependencies", "Open source"].enumerated()), id: \.offset) { i, item in
                if i > 0 {
                    Rectangle().fill(orange).frame(width: 5, height: 5).rotationEffect(.degrees(45))
                }
                Text(item)
            }
        }
        .font(.system(size: 15, design: .monospaced))
        .foregroundStyle(cream.opacity(0.92))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.white.opacity(0.04)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
    }

    /// Right side: a slice of a Mac's screen with the menu bar and the open panel,
    /// bleeding off the right and bottom edges.
    private var screen: some View {
        VStack(alignment: .trailing, spacing: 7) {
            MenuBarStrip(state: SocialCard.state, scheme: .dark, highlighted: true)
            PanelCard(state: SocialCard.state, scheme: .dark)
                .padding(.trailing, 112)
        }
        .frame(width: 515, alignment: .topTrailing)
        .background(Backdrop(scheme: .dark))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0, bottomTrailingRadius: 0,
                                          topTrailingRadius: 0, style: .continuous))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0, bottomTrailingRadius: 0,
                                        topTrailingRadius: 0, style: .continuous)
            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .scaleEffect(1.22, anchor: .topLeading)
        .shadow(color: .black.opacity(0.45), radius: 30, y: 10)
    }
}
