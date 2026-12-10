// Renders the App Store banners (designed screenshots) from AppStore/screenshots.
// Run from the repo root:  swift AppStore/banners/render.swift
// Output: AppStore/banners/<name>-6.9.png (1320×2868) – resize to 1206×2622 for 6.3″ with sips.
import AppKit

struct Banner { let file, headline, subline, shot: String; let background, edge: NSColor }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let pink = rgb(1.0, 0.18, 0.494), pinkEdge = rgb(0.80, 0.10, 0.37)
let teal = rgb(0.07, 0.76, 0.69), tealEdge = rgb(0.04, 0.58, 0.53)
let flame = rgb(1.0, 0.45, 0.10), flameEdge = rgb(0.82, 0.32, 0.04)
let bezel = rgb(0.11, 0.11, 0.12)

let banners = [
    Banner(file: "01-foto", headline: "Foto. Weiter.\nFertig.", subline: "Dein Essen in Sekunden getrackt",
           shot: "01-review", background: pink, edge: pinkEdge),
    Banner(file: "02-tag", headline: "Dein Tag auf\neinen Blick", subline: "Kalorien, Makros, Wasser und Schritte",
           shot: "02-diary", background: teal, edge: tealEdge),
    Banner(file: "03-freunde", headline: "Zusammen\ndranbleiben", subline: "Check-ins teilen, Flammen wachsen lassen",
           shot: "03-social", background: flame, edge: flameEdge),
]

let W: CGFloat = 1320, H: CGFloat = 2868, margin: CGFloat = 90
func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: size) ?? base
}
func attributed(_ text: String, _ font: NSFont, _ color: NSColor, lineHeight: CGFloat) -> NSAttributedString {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    p.minimumLineHeight = lineHeight; p.maximumLineHeight = lineHeight
    return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
}

let root = FileManager.default.currentDirectoryPath
for b in banners {
    let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)          // top-left origin
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

    b.background.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()

    // Text
    let width = W - 2 * margin
    let head = attributed(b.headline, rounded(132, .heavy), .white, lineHeight: 146)
    let headH = head.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).height
    head.draw(with: NSRect(x: margin, y: 190, width: width, height: headH), options: [.usesLineFragmentOrigin])
    let sub = attributed(b.subline, rounded(56, .bold), NSColor.white.withAlphaComponent(0.9), lineHeight: 68)
    let subY = 190 + headH + 34
    let subH = sub.boundingRect(with: NSSize(width: width, height: 400), options: [.usesLineFragmentOrigin]).height
    sub.draw(with: NSRect(x: margin, y: subY, width: width, height: subH), options: [.usesLineFragmentOrigin])

    // Phone with a darker bottom edge (the 3D key look of the design system – flat, no shadow)
    let img = NSImage(contentsOfFile: "\(root)/AppStore/screenshots/\(b.shot).png")!
    let ratio = img.size.height / img.size.width
    let top = subY + subH + 90, bottomSpace: CGFloat = 120, frame: CGFloat = 26
    let screenH = H - top - bottomSpace - 2 * frame
    let screenW = screenH / ratio
    let phone = NSRect(x: (W - screenW) / 2 - frame, y: top, width: screenW + 2 * frame, height: screenH + 2 * frame)
    let outer: CGFloat = 150
    b.edge.setFill(); NSBezierPath(roundedRect: phone.offsetBy(dx: 0, dy: 30), xRadius: outer, yRadius: outer).fill()
    bezel.setFill(); NSBezierPath(roundedRect: phone, xRadius: outer, yRadius: outer).fill()
    let screen = phone.insetBy(dx: frame, dy: frame)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: screen, xRadius: outer - frame, yRadius: outer - frame).addClip()
    img.draw(in: screen, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()

    let out = URL(fileURLWithPath: "\(root)/AppStore/banners/\(b.file)-6.9.png")
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
    print("✓", out.lastPathComponent)
}
