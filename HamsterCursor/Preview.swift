import AppKit
import ImageIO

func bitmap(_ w: Int, _ h: Int, _ paint: (CGContext) -> Void) -> CGImage {
  let c = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.translateBy(x: 0, y: CGFloat(h))
  c.scaleBy(x: 1, y: -1)
  paint(c)
  return c.makeImage()!
}

func exportIcon(_ path: String) {
  let url = URL(fileURLWithPath: path)
  let dest = CGImageDestinationCreateWithURL(url as CFURL, "com.apple.icns" as CFString, 5, nil)!
  for size in [64, 128, 256, 512, 1024] {
    let image = bitmap(size, size) { c in
      c.scaleBy(x: Double(size) / 128, y: Double(size) / 128)
      c.setFillColor(CGColor(red: 1, green: 0.86, blue: 0.69, alpha: 1))
      c.addPath(
        CGPath(
          roundedRect: CGRect(x: 9, y: 9, width: 110, height: 110), cornerWidth: 25,
          cornerHeight: 25, transform: nil))
      c.fillPath()
      c.translateBy(x: 10, y: 10)
      c.scaleBy(x: 0.84, y: 0.84)
      drawHamster(c, Pose(), .honey)
    }
    CGImageDestinationAddImage(dest, image, nil)
  }
  precondition(CGImageDestinationFinalize(dest))
}

func testAnimation() {
  var m = Motion()
  func step(_ x: Double = 0, _ mask: Int = 0) { m.step(CGPoint(x: x, y: 0), mask, 1 / 120, false) }
  for i in 0..<120 { step(Double(i) * 9) }
  precondition(m.facing == -1 && m.pose.stride > 0.98 && m.pose.speed > 0.8)
  for _ in 0..<840 { step() }
  precondition(m.pose.sleep > 0.95 && m.pose.stride < 0.01)
  for _ in 0..<30 { step(0, 1) }
  precondition(m.pose.sleep < 0.1 && m.pose.left > 0.95 && m.pose.right == 0)
  for _ in 0..<70 { step(0, 2) }
  precondition(m.pose.right > 0.95 && m.pose.left < 0.01)
  m.spin(1)
  step()
  precondition(m.roll > 0)
  m.step(.zero, 0, 1 / 60, true)
  precondition(m.roll == 0)
  var look = Motion()
  for i in 1...36 { look.step(CGPoint(x: -3 * i, y: 2 * i), 0, 1 / 120, false) }
  precondition(look.pose.yaw < -0.65 && look.pose.pitch > 0.28 && look.pose.tumble == 0)
  for i in 1...42 { look.step(CGPoint(x: -108 + i * 18, y: 72 - i * 6), 0, 1 / 120, false) }
  precondition(
    look.pose.tumble > 3 && look.pose.tumble < 3.3 && look.pose.axisX > 0.9
      && look.pose.axisY > 0.25)
  for _ in 0..<160 { look.step(look.last, 0, 1 / 120, false) }
  precondition(look.pose.tumble == 0 && look.pose.yaw > 0.85)
  look.step(.zero, 0, 1 / 60, true)
  precondition(look.pose.tumble == 0 && look.pose.yaw == 0)
  print("Motion tests passed")
  guard let path = CommandLine.arguments.dropFirst(2).first else { return }
  let palette = bitmap(660, 240) { c in
    for (i, coat) in Coat.allCases.enumerated() {
      c.saveGState()
      c.translateBy(x: Double(i) * 220, y: 0)
      c.setFillColor(
        [
          CGColor(red: 1, green: 0.94, blue: 0.83, alpha: 1),
          CGColor(red: 0.94, green: 0.84, blue: 0.82, alpha: 1),
          CGColor(red: 0.2, green: 0.23, blue: 0.31, alpha: 1),
        ][i])
      c.fill(CGRect(x: 0, y: 0, width: 220, height: 240))
      var pose = Motion()
      var place = Placement()
      let direction = [CGPoint(x: 2, y: 0), CGPoint(x: -2, y: 0), CGPoint(x: 0, y: 2)][i]
      let screen = CGRect(x: -1500, y: -1500, width: 3000, height: 3000)
      for t in 0...106 {
        let delta = t < 65 ? direction : CGPoint.zero
        if t == 87 { pose.mouseDown(i == 0 ? 1 : 2) }
        pose.step(CGPoint(x: pose.last.x + delta.x, y: pose.last.y + delta.y), 0, 1 / 120, false)
        place.step(
          motion: pose, point: pose.last, screen: screen, width: 166, dt: 1 / 120, reduced: false)
      }
      drawCompanion(
        c, motion: pose, placement: place, width: 166,
        anchor: CGPoint(x: 110 - 107 * place.offset.x, y: 120 - 107 * place.offset.y), coat: coat,
        cache: nil)
      c.restoreGState()
    }
  }
  let png = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("png")
  try! NSBitmapImageRep(cgImage: palette).representation(using: .png, properties: [:])!.write(
    to: png)
  let frames = 228
  let dest = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: path) as CFURL, "com.compuserve.gif" as CFString, frames, nil)!
  CGImageDestinationSetProperties(
    dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
  var preview = Motion()
  var place = Placement()
  let screen = CGRect(x: -2000, y: -2000, width: 4000, height: 4000)
  let size = 137.0
  for frame in 0..<frames {
    let t = Double(frame) / 30
    func ramp(_ start: Double, _ duration: Double) -> Double {
      0.5 - 0.5 * cos(max(0, min(1, (t - start) / duration)) * Double.pi)
    }
    let x = 173 + 296 * ramp(0.25, 1.25) - 296 * ramp(4.10, 1.18)
    let y = 265 - 135 * ramp(2.15, 1.20) + 135 * ramp(6.1, 0.8)
    let point = CGPoint(x: x, y: -y)
    if frame == 0 { preview.last = point }
    if [48, 104, 162, 210].contains(frame) { preview.mouseDown(frame == 162 ? 2 : 1) }
    preview.step(point, 0, 1 / 30, false)
    place.step(
      motion: preview, point: point, screen: screen, width: size, dt: 1 / 30, reduced: false)
    let image = bitmap(642, 428) { c in
      c.setFillColor(CGColor(red: 0.91, green: 0.916, blue: 0.926, alpha: 1))
      c.fill(CGRect(x: 0, y: 0, width: 642, height: 428))
      drawCompanion(
        c, motion: preview, placement: place, width: size, anchor: CGPoint(x: x, y: y),
        coat: .honey, cache: nil)
    }
    CGImageDestinationAddImage(
      dest, image,
      [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame % 3 == 0 ? 0.04 : 0.03]]
        as CFDictionary)
  }
  precondition(CGImageDestinationFinalize(dest))
}
