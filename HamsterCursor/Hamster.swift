import AppKit
import CoreGraphics

enum Coat: Int, CaseIterable {
  case honey, cocoa, snow
}

struct Pose {
  var seed = CGPoint(x: -77, y: 13)
  var earFlex = 0.0, jiggle = 0.0, cheekLag = 0.0
  var gazeX = 0.0, gazeY = 0.0
  var yaw = 0.0, pitch = 0.0, tumble = 0.0
  var axisX = 1.0, axisY = 0.0
  var time: Double = 0
  var phase: Double = 0
  var running = 0.0
  var stride: Double = 0
  var speed: Double = 0
  var sleep: Double = 0
  var left: Double = 0
  var right: Double = 0
  var stretch: Double = 0
  var blink: Double = 0
}

private struct Brush {
  let c: CGContext
  func color(_ n: Int) -> CGColor {
    CGColor(
      red: Double(n >> 16) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255,
      alpha: 1)
  }
  func line(_ path: CGPath, _ ink: Int, _ width: Double) {
    c.addPath(path)
    c.setStrokeColor(color(ink))
    c.setLineWidth(width)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.strokePath()
  }
  func fill(_ path: CGPath, _ ink: Int) {
    c.addPath(path)
    c.setFillColor(color(ink))
    c.fillPath()
  }
  func curve(
    _ x: Double, _ y: Double, _ a: Double, _ b: Double, _ u: Double, _ v: Double, _ endX: Double,
    _ endY: Double
  ) -> CGMutablePath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x, y: y))
    p.bend(a, b, u, v, endX, endY)
    return p
  }
}

extension CGMutablePath {
  fileprivate func bend(
    _ a: Double, _ b: Double, _ u: Double, _ v: Double, _ x: Double, _ y: Double
  ) {
    addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: u, y: v))
  }
}

func drawSeed(_ c: CGContext) {
  let b = Brush(c: c)
  let shape = b.curve(0, 0, 7, 1, 19, 3, 18, 12)
  shape.bend(17, 20, 8, 20, 5, 14)
  shape.bend(2, 9, 1, 4, 0, 0)
  b.line(shape, 0xffffff, 5)
  b.fill(shape, 0x483136)
  b.line(shape, 0x39232a, 1.6)
  b.line(b.curve(3, 3, 6, 7, 8, 13, 13, 15), 0xffe9bf, 2.1)
  b.line(b.curve(6, 3, 10, 5, 14, 8, 15, 11), 0xc09c84, 1.5)
}

private let contactShadow = CGGradient(
  colorsSpace: CGColorSpaceCreateDeviceRGB(),
  colors: [
    CGColor(red: 0.13, green: 0.10, blue: 0.12, alpha: 0.21),
    CGColor(red: 0.15, green: 0.11, blue: 0.12, alpha: 0.11),
    CGColor(red: 0.18, green: 0.14, blue: 0.16, alpha: 0.0),
  ] as CFArray, locations: [0, 0.49, 1])!

func drawGroundShadow(_ c: CGContext, _ pose: Pose, _ size: Double) {
  c.saveGState()
  c.scaleBy(x: size / 128, y: size / 128)
  let step = sin(pose.phase) * pose.stride
  let lift = step * step * 0.24 + abs(sin(pose.tumble / 2)) * 0.23
  c.translateBy(x: 5, y: 50 + pose.sleep * 0.8)
  c.scaleBy(x: 49 + pose.sleep * 4 - lift * 9, y: 10.5 + lift * 2)
  c.setAlpha(0.90 - lift)
  c.drawRadialGradient(
    contactShadow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
  c.restoreGState()
}

func drawCompanion(
  _ c: CGContext, motion: Motion, placement: Placement, width: Double, anchor: CGPoint, coat: Coat,
  cache: RestFrames?
) {
  var pose = motion.pose
  let a = placement.angle
  let center = placement.offset
  let radius = hypot(center.x, center.y)
  pose.seed = CGPoint(
    x: -128 * radius * cos(a - motion.roll), y: -128 * radius * sin(a - motion.roll))
  c.saveGState()
  defer { c.restoreGState() }
  c.translateBy(x: anchor.x, y: anchor.y)
  c.saveGState()
  c.translateBy(x: center.x * width, y: center.y * width)
  drawGroundShadow(c, pose, width)
  c.rotate(by: motion.roll)
  c.scaleBy(x: width / 128, y: width / 128)
  c.translateBy(x: -64, y: -64)
  drawHamster(c, pose, coat, cache: cache)
  c.restoreGState()
  c.rotate(by: a - .pi / 4 + (pose.right - pose.left) * 0.23)
  let seedScale = width / (105 - 9 * pow(sin(a * 2), 2))
  c.scaleBy(x: seedScale, y: seedScale)
  drawSeed(c)
}
