import AppKit

struct Placement {
  static let side = 224.0
  private(set) var angle = -0.20
  private(set) var offset = CGPoint(x: 0.61, y: -0.12)

  mutating func step(
    motion: Motion, point: CGPoint, screen: CGRect, width: CGFloat, dt: Double, reduced: Bool
  ) {
    let heading = motion.heading
    let desired = atan2(
      -heading.y - 0.36 * abs(heading.x), -heading.x + 0.51 * pow(max(0, -heading.y), 8))
    let delta = atan2(sin(desired - angle), cos(desired - angle))
    let turn = min(dt * 15, abs(delta) * (1 - exp(-dt * 17)))
    let next = reduced ? desired : angle + (delta < 0 ? -turn : turn)
    let drift = motion.offset(for: width)
    let stretch =
      min(0.065, hypot(drift.x, drift.y) / width * 0.5)
      * (1 - max(motion.pose.left, motion.pose.right))
    func distance(_ radians: Double) -> Double {
      let diagonal = sin(2 * radians)
      return 0.604 + 0.082 * diagonal * diagonal + stretch
    }
    func fits(_ radians: Double) -> Bool {
      let r = width * distance(radians)
      let x = point.x + cos(radians) * r
      let y = point.y - sin(radians) * r
      return x >= screen.minX + width * 0.47 && x <= screen.maxX - width * 0.47
        && y >= screen.minY + width * 0.48 && y <= screen.maxY - width * 0.48
    }
    angle = next
    if !fits(angle) {
      // A diagonal must leave room for the complete outline even with zero follow distance.
      var closest = Double.infinity
      for i in 0..<96 {
        let candidate = Double(i) * Double.pi / 48
        if !fits(candidate) { continue }
        let score = 1 - cos(candidate - next) + 0.22 * (1 - cos(candidate - desired))
        if score < closest {
          closest = score
          angle = candidate
        }
      }
    }
    angle = atan2(sin(angle), cos(angle))
    let radius = distance(angle)
    offset = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
  }

  // Put the entire window on one side of the hot spot so a window picker never targets it.
  func frame(at mouse: CGPoint) -> CGRect {
    let w = Self.side
    var x = mouse.x - w / 2
    var y = mouse.y - w / 2
    if abs(offset.x) >= abs(offset.y) {
      x = offset.x > 0 ? floor(mouse.x) + 1 : ceil(mouse.x) - 1 - w
    } else {
      y = offset.y > 0 ? ceil(mouse.y) - 1 - w : floor(mouse.y) + 1
    }
    return CGRect(x: x, y: y, width: w, height: w)
  }

  var anchor: CGPoint {
    let w = Self.side
    if abs(offset.x) >= abs(offset.y) { return CGPoint(x: offset.x > 0 ? 0 : w, y: w / 2) }
    return CGPoint(x: w / 2, y: offset.y > 0 ? 0 : w)
  }
}
