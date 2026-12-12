// Builds the app icon from Resources/AppIcon.svg with the Command Line Tools
// alone (AppKit renders the SVG, iconutil packs the icns):
//
//   swift scripts/make-icon.swift
//
// Run from the repository root. Writes:
//   Resources/AppIcon.icns       every macOS size, with the drop shadow
//   Resources/AppIcon-1024.png   the 1024 px master
//   docs/images/icon.png         512 px, for the README and the site
//   docs/favicon.svg             the body alone (no inset), for the site
import AppKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("Resources/AppIcon.svg")
guard let svgText = try? String(contentsOf: source, encoding: .utf8) else { fail("cannot read \(source.path)") }
guard let svg = NSImage(contentsOf: source) else { fail("AppKit cannot render \(source.path)") }

/// One square PNG at `px` pixels, with the macOS icon drop shadow scaled to it.
func png(_ px: Int) -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else { fail("no bitmap for \(px) px") }
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(px) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale,
                  color: NSColor(white: 0, alpha: 0.32).cgColor)
    svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else { fail("cannot encode \(px) px") }
    return data
}

func write(_ data: Data, _ relative: String) {
    let url = root.appendingPathComponent(relative)
    do { try data.write(to: url) } catch { fail("cannot write \(relative): \(error)") }
    print("wrote \(relative)")
}

// iconset -> icns
let iconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("AgenticAppleIcon-\(UUID().uuidString).iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for base in [16, 32, 128, 256, 512] {
    try? png(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try? png(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
do { try iconutil.run() } catch { fail("cannot run iconutil: \(error)") }
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fail("iconutil failed (\(iconutil.terminationStatus))") }
print("wrote Resources/AppIcon.icns")

write(png(1024), "Resources/AppIcon-1024.png")
write(png(512), "docs/images/icon.png")

// The favicon is the same drawing cropped to the body, without the comment.
var favicon = svgText.replacingOccurrences(of: #"viewBox="0 0 1024 1024" width="1024" height="1024""#,
                                           with: #"viewBox="100 100 824 824" width="64" height="64""#)
if let start = favicon.range(of: "<!--"), let end = favicon.range(of: "-->\n", range: start.upperBound..<favicon.endIndex) {
    favicon.removeSubrange(start.lowerBound..<end.upperBound)
}
guard favicon.contains(#"viewBox="100 100 824 824""#) else { fail("unexpected <svg> header in AppIcon.svg") }
write(Data(favicon.utf8), "docs/favicon.svg")
