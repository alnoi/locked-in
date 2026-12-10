import AppKit
import CoreImage

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let size = NSSize(width: 3840, height: 2160)
let layoutSize = NSSize(width: 660, height: 420)
let accent = NSColor(srgbRed: 0.44, green: 0.35, blue: 1, alpha: 1)

func text(_ value: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
  let paragraph = NSMutableParagraphStyle()
  paragraph.alignment = .center
  (value as NSString).draw(in: NSRect(x: 24, y: y, width: 612, height: size * 1.6), withAttributes: [
    .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: paragraph,
  ])
}

for scale in [1, 2] {
  guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
    pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Cannot render DMG background") }
  bitmap.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
  NSColor(srgbRed: 0.10, green: 0.10, blue: 0.125, alpha: 1).setFill()
  NSRect(origin: .zero, size: size).fill()
  // Finder anchors the artwork at the top left; keep the original layout there.
  context.cgContext.translateBy(x: 0, y: size.height - layoutSize.height)
  let bounds = NSRect(origin: .zero, size: layoutSize)
  NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.10, blue: 0.125, alpha: 1),
    ending: NSColor(srgbRed: 0.155, green: 0.145, blue: 0.19, alpha: 1))!.draw(in: NSRect(x: 0, y: 0, width: size.width, height: layoutSize.height), angle: 90)
  guard let panelContext = CGContext(data: nil, width: 660 * scale, height: 420 * scale,
    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("Cannot render DMG panel") }
  panelContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
  panelContext.setFillColor(NSColor(srgbRed: 0.72, green: 0.69, blue: 0.82, alpha: 1).cgColor)
  for x: CGFloat in [180, 480] {
    panelContext.addEllipse(in: CGRect(x: x - 112, y: 98, width: 224, height: 224))
  }
  panelContext.fillPath()
  let connection = CGMutablePath()
  connection.move(to: CGPoint(x: 236, y: 307))
  connection.addCurve(to: CGPoint(x: 330, y: 286),
    control1: CGPoint(x: 276, y: 297), control2: CGPoint(x: 292, y: 286))
  connection.addCurve(to: CGPoint(x: 424, y: 307),
    control1: CGPoint(x: 368, y: 286), control2: CGPoint(x: 384, y: 297))
  connection.addLine(to: CGPoint(x: 424, y: 113))
  connection.addCurve(to: CGPoint(x: 330, y: 134),
    control1: CGPoint(x: 384, y: 123), control2: CGPoint(x: 368, y: 134))
  connection.addCurve(to: CGPoint(x: 236, y: 113),
    control1: CGPoint(x: 292, y: 134), control2: CGPoint(x: 276, y: 123))
  connection.closeSubpath()
  panelContext.addPath(connection)
  panelContext.fillPath()
  guard let panelImage = panelContext.makeImage() else { fatalError("Cannot encode DMG panel") }
  let softPanel = CIImage(cgImage: panelImage).applyingFilter("CIGaussianBlur",
    parameters: [kCIInputRadiusKey: 32 * scale])
  guard let renderedPanel = CIContext().createCGImage(softPanel,
    from: CGRect(x: 0, y: 0, width: 660 * scale, height: 420 * scale)) else {
    fatalError("Cannot soften DMG panel")
  }
  context.cgContext.draw(renderedPanel, in: bounds)
  text("TrackIt", y: 340, size: 29, weight: .semibold, color: .white)
  text("Make room for your life.", y: 316, size: 13, weight: .regular, color: .white.withAlphaComponent(0.48))
  let arrow = NSBezierPath()
  arrow.move(to: NSPoint(x: 303, y: 230)); arrow.line(to: NSPoint(x: 356, y: 230))
  arrow.move(to: NSPoint(x: 344, y: 242)); arrow.line(to: NSPoint(x: 356, y: 230)); arrow.line(to: NSPoint(x: 344, y: 218))
  arrow.lineWidth = 3; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
  accent.withAlphaComponent(0.9).setStroke(); arrow.stroke()
  text("Перетащи TrackIt в «Программы»", y: 67, size: 16, weight: .medium, color: .white.withAlphaComponent(0.88))
  text("Drag TrackIt into Applications", y: 46, size: 12, weight: .regular, color: .white.withAlphaComponent(0.45))
  text("trackit.day", y: 12, size: 10, weight: .medium, color: .white.withAlphaComponent(0.28))
  NSGraphicsContext.restoreGraphicsState()
  let filename = scale == 1 ? "background.png" : "background@2x.png"
  guard let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode DMG background") }
  try data.write(to: output.appendingPathComponent(filename))
}
