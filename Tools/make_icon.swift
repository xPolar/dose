import AppKit
import CoreGraphics
import Foundation

let out = CommandLine.arguments[1]
let size = Int(CommandLine.arguments[2]) ?? 1024
let s = CGFloat(size)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
let ke = log(2.0) / 600, ka = 0.0157
func bead(_ t: Double) -> Double { t <= 0 ? 0 : ka / (ka - ke) * (exp(-ke * t) - exp(-ka * t)) }
func amount(_ t: Double) -> Double { 0.5 * bead(t) + 0.5 * bead(t - 240) }
let maxT = 1200.0
var maxA = 0.0
for i in 0...600 { maxA = max(maxA, amount(Double(i) * 2)) }
let left = s * 0.14, right = s * 0.86, base = s * 0.30, top = s * 0.72
func pt(_ t: Double) -> CGPoint {
    CGPoint(x: left + (right - left) * CGFloat(t / maxT), y: base + (top - base) * CGFloat(amount(t) / maxA))
}
let path = CGMutablePath()
path.move(to: CGPoint(x: left, y: base))
for i in 0...300 { path.addLine(to: pt(Double(i) * maxT / 300)) }
let area = path.mutableCopy()!
area.addLine(to: CGPoint(x: right, y: base))
area.closeSubpath()
ctx.saveGState()
ctx.addPath(area)
ctx.clip()
let grad = CGGradient(colorsSpace: cs, colors: [CGColor(red: 0.49, green: 0.62, blue: 1, alpha: 0.55), CGColor(red: 0.49, green: 0.62, blue: 1, alpha: 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: base), options: [])
ctx.restoreGState()
ctx.setShadow(offset: .zero, blur: s * 0.035, color: CGColor(red: 0.37, green: 0.95, blue: 0.76, alpha: 0.9))
ctx.setStrokeColor(CGColor(red: 0.37, green: 0.95, blue: 0.76, alpha: 1))
ctx.setLineWidth(s * 0.028)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.addPath(path)
ctx.strokePath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
ctx.setLineWidth(s * 0.006)
ctx.move(to: CGPoint(x: left, y: base - s * 0.04))
ctx.addLine(to: CGPoint(x: right, y: base - s * 0.04))
ctx.strokePath()
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
