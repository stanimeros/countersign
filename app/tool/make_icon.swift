// Draws the app icon in code: a seal ring with a gap, a signal dot in the gap, and a
// signature check inside, glowing ice-cyan on near-black. Regenerate with:
//   swift tool/make_icon.swift ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png

import AppKit
import CoreGraphics
import Foundation

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
  CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
// No alpha channel: App Store icons must be opaque.
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(size)) // draw with y going down
ctx.scaleBy(x: 1, y: -1)
let c = CGPoint(x: 512, y: 512)
let signal: UInt32 = 0x7DF3FF

// Background: deep radial falloff, a little lighter just above centre.
ctx.setFillColor(rgb(0x04060A)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
let bg = CGGradient(colorsSpace: space, colors: [rgb(0x10202A), rgb(0x070B10), rgb(0x04060A)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawRadialGradient(bg, startCenter: CGPoint(x: 512, y: 440), startRadius: 0, endCenter: c, endRadius: 760, options: [])

// Faint outer orbit.
ctx.setStrokeColor(rgb(signal, 0.07)); ctx.setLineWidth(3)
ctx.strokeEllipse(in: CGRect(x: 512 - 400, y: 512 - 400, width: 800, height: 800))

func glow(_ blur: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
  ctx.saveGState()
  ctx.setShadow(offset: .zero, blur: blur, color: rgb(signal, alpha))
  draw()
  ctx.restoreGState()
}

// Seal ring with a gap at the top right, where the signal dot sits.
let r: CGFloat = 300
let gapAt = -CGFloat.pi / 4 // top right (y down)
let gap: CGFloat = 0.34
func ring() {
  ctx.setStrokeColor(rgb(signal)); ctx.setLineWidth(26); ctx.setLineCap(.round)
  ctx.addArc(center: c, radius: r, startAngle: gapAt + gap, endAngle: gapAt - gap + 2 * .pi, clockwise: false)
  ctx.strokePath()
}
glow(70, 0.55, ring)
ring()

// Signal dot in the gap.
let dot = CGPoint(x: c.x + r * cos(gapAt), y: c.y + r * sin(gapAt))
glow(60, 0.9) { ctx.setFillColor(rgb(signal)); ctx.fillEllipse(in: CGRect(x: dot.x - 30, y: dot.y - 30, width: 60, height: 60)) }
ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillEllipse(in: CGRect(x: dot.x - 14, y: dot.y - 14, width: 28, height: 28))

// The countersignature: a check that finishes as a pen stroke.
func check() -> CGPath {
  let p = CGMutablePath()
  p.move(to: CGPoint(x: 352, y: 528))
  p.addCurve(to: CGPoint(x: 462, y: 628), control1: CGPoint(x: 392, y: 560), control2: CGPoint(x: 430, y: 600))
  p.addCurve(to: CGPoint(x: 668, y: 408), control1: CGPoint(x: 530, y: 540), control2: CGPoint(x: 600, y: 450))
  return p
}
glow(80, 0.75) {
  ctx.addPath(check()); ctx.setStrokeColor(rgb(signal)); ctx.setLineWidth(52); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
}
// White core fading to cyan along the stroke.
ctx.saveGState()
ctx.addPath(check()); ctx.setLineWidth(52); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.replacePathWithStrokedPath(); ctx.clip()
let ink = CGGradient(colorsSpace: space, colors: [rgb(signal), rgb(0xE9FDFF)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(ink, start: CGPoint(x: 352, y: 600), end: CGPoint(x: 668, y: 408), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
