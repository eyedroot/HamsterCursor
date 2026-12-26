import AppKit

func testSoftMotion() {
  func run(_ fps: Double) -> (Pose, Pose, Pose) {
    var motion = Motion()
    let dt = 1 / fps
    var point = CGPoint.zero
    var afterClick = Pose()
    var afterFlick = Pose()
    for i in 0..<Int(2.4 * fps) {
      let time = Double(i) * dt
      if time >= 0.4 && time < 0.5 { point.x += 2100 * dt }
      let mask = time < 0.05 ? 1 : 0
      motion.step(point, mask, dt, false)
      if i == Int(0.04 * fps) { afterClick = motion.pose }
      if i == Int(1.2 * fps) { afterFlick = motion.pose }
    }
    return (afterClick, afterFlick, motion.pose)
  }

  let slow = run(60)
  let fast = run(120)
  precondition(abs(slow.0.jiggle) > 0.01 && abs(slow.0.earFlex) > 0.001)
  precondition(abs(fast.0.jiggle) > 0.01 && abs(fast.0.earFlex) > 0.001)
  precondition(abs(slow.1.jiggle) > 0.005 && abs(fast.1.jiggle) > 0.005)
  for pose in [slow.2, fast.2] {
    precondition(
      abs(pose.earFlex) < 0.002 && abs(pose.jiggle) < 0.002 && abs(pose.cheekLag) < 0.002)
    precondition(pose.tumble == 0 && pose.yaw > 0.85)
  }
  precondition(abs(slow.1.jiggle - fast.1.jiggle) < 0.05)
  precondition(abs(slow.1.earFlex - fast.1.earFlex) < 0.02)
  precondition(abs(slow.1.cheekLag - fast.1.cheekLag) < 0.04)

  var reduced = Motion()
  reduced.step(CGPoint(x: 40, y: 0), 1, 1 / 60, false)
  reduced.step(CGPoint(x: 50, y: 0), 1, 1 / 60, true)
  precondition(reduced.pose.earFlex == 0 && reduced.pose.jiggle == 0 && reduced.pose.cheekLag == 0)
  precondition(reduced.pose.tumble == 0 && reduced.pose.yaw == 0 && reduced.pose.pitch == 0)
  var tracker = Motion()
  tracker.step(CGPoint(x: 20, y: 10), 0, 1 / 60, false)
  let trail = tracker.offset(for: 62)
  precondition(trail.x < 0 && trail.y > 0 && hypot(trail.x, trail.y) < 62 * 0.18)
  for _ in 0..<30 { tracker.step(tracker.last, 0, 1 / 60, false) }
  let rest = tracker.offset(for: 62)
  precondition(hypot(rest.x, rest.y) < 0.001)
  tracker.step(.zero, 0, 1 / 60, true)
  precondition(tracker.offset(for: 62) == .zero)
  print("Soft motion tests passed")
}

func testCoatEdges() {
  guard let renderer = CoatRenderer.shared else { fatalError("Metal shader unavailable") }
  for width in [88, 124, 172] {
    var partialCounts = [Int]()
    for index in 0..<12 {
      var p = Pose()
      p.tumble = Double(index) * .pi / 6
      p.axisX = 0.6
      p.axisY = 0.8
      p.left = index == 0 ? 1 : 0
      guard let image = renderer.render(p, .honey, width),
        let bytes = image.dataProvider?.data, let pixels = CFDataGetBytePtr(bytes)
      else {
        fatalError("Missing rendered hamster")
      }
      var levels = Set<UInt8>()
      var partial = 0
      var opaque = 0
      var border = 0
      for y in 0..<width {
        for x in 0..<width {
          let i = y * image.bytesPerRow + x * 4
          let alpha = pixels[i + 3]
          precondition(max(pixels[i], pixels[i + 1], pixels[i + 2]) <= alpha)
          if x == 0 || y == 0 || x == width - 1 || y == width - 1 {
            precondition(alpha < 10, "Clipped edge at \(x),\(y) frame \(index)")
          }
          if alpha == 255 { opaque += 1 }
          if alpha > 250 && pixels[i] > 248 && pixels[i + 1] > 248 && pixels[i + 2] > 246 {
            border += 1
          }
          if alpha > 0 && alpha < 255 {
            levels.insert(alpha)
            partial += 1
          }
        }
      }
      precondition(border > width * 2, "Missing outline")
      precondition(opaque > width * width / 4 && partial > width * 2 && levels.count > 64)
      partialCounts.append(partial)
    }
    print("Edge coverage", width, "px, 12 angles, minimum blended pixels", partialCounts.min()!)
  }
}

func testHeading() {
  func angleDifference(_ a: Double, _ b: Double) -> Double {
    abs(atan2(sin(a - b), cos(a - b)))
  }
  for hz in [60.0, 120.0] {
    let dt = 1 / hz
    let directions: [(Double, Double)] = [
      (0, -1), (1, -1), (1, 0), (1, 1),
      (0, 1), (-1, 1), (-1, 0), (-1, -1),
    ]
    for (x, y) in directions {
      var motion = Motion()
      let length = hypot(x, y)
      let vx = x / length * 320
      let vy = y / length * 320
      let expectedYaw = atan2(vx, -vy)
      for _ in 0..<Int(0.6 * hz) {
        let next = CGPoint(x: motion.last.x + vx * dt, y: motion.last.y + vy * dt)
        motion.step(next, 0, dt, false)
      }
      let movingPhase = motion.pose.phase
      precondition(motion.pose.running > 0.6, "Running must start in every direction")
      precondition(motion.pose.tumble == 0, "Ordinary movement must not trigger a roll")
      precondition(
        angleDifference(motion.pose.yaw, expectedYaw) < 0.4,
        "Heading must follow motion, including facing away on upward movement")
      for _ in 0..<Int(0.25 * hz) {
        let next = CGPoint(x: motion.last.x + vx * dt, y: motion.last.y + vy * dt)
        motion.step(next, 0, dt, false)
      }
      precondition(motion.pose.phase > movingPhase, "Running must animate the feet")
      for _ in 0..<Int(1.2 * hz) { motion.step(motion.last, 0, dt, false) }
      precondition(motion.pose.running < 0.03, "Running must stop after the pointer stops")
      precondition(
        angleDifference(motion.pose.yaw, expectedYaw) < 0.5,
        "The last heading should remain stable at rest")
    }
    for button in [1, 2] {
      var motion = Motion()
      for _ in 0..<Int(0.4 * hz) {
        motion.step(CGPoint(x: motion.last.x + 220 * dt, y: motion.last.y), 0, dt, false)
      }
      motion.mouseDown(button)
      var leftPeak = 0.0
      var rightPeak = 0.0
      for _ in 0..<Int(0.4 * hz) {
        motion.step(motion.last, 0, dt, false)
        leftPeak = max(leftPeak, motion.pose.left)
        rightPeak = max(rightPeak, motion.pose.right)
      }
      if button == 1 {
        precondition(leftPeak > 0.9 && rightPeak < 0.01, "Left click uses the left paw")
      } else {
        precondition(rightPeak > 0.9 && leftPeak < 0.01, "Right click uses the right paw")
      }
      for _ in 0..<Int(0.5 * hz) { motion.step(motion.last, 0, dt, false) }
      precondition(motion.pose.left == 0 && motion.pose.right == 0, "Click animation must finish")
    }
    var vertical = Motion()
    for _ in 0..<Int(0.15 * hz) {
      vertical.step(CGPoint(x: 0, y: vertical.last.y + 2100 * dt), 0, dt, false)
    }
    precondition(vertical.pose.tumble == 0, "Upward movement must not trigger a somersault")
    var flick = Motion()
    for _ in 0..<Int(0.15 * hz) {
      flick.step(CGPoint(x: flick.last.x + 2100 * dt, y: 0), 0, dt, false)
    }
    precondition(flick.pose.tumble > 0, "A fast horizontal flick should trigger a roll")
    for _ in 0..<Int(1.2 * hz) { flick.step(flick.last, 0, dt, false) }
    precondition(flick.pose.tumble == 0, "The roll must finish after movement stops")
  }
  print("Heading tests passed")
}

func testPressClips() {
  func angleDifference(_ a: Double, _ b: Double) -> Double {
    abs(atan2(sin(a - b), cos(a - b)))
  }
  for button in [1, 2, 4] {
    var motion = Motion()
    let dt = 1.0 / 120
    for _ in 0..<120 { motion.step(.zero, 0, dt, false) }
    var control = motion
    motion.mouseDown(button)
    for _ in 0..<23 {
      motion.step(.zero, 0, dt, false)
      control.step(.zero, 0, dt, false)
    }
    precondition(motion.pose.left == (button == 2 ? 0 : 1))
    precondition(motion.pose.right == (button == 1 ? 0 : 1))
    precondition(angleDifference(motion.pose.yaw, control.pose.yaw) < 0.03)
    precondition(abs(motion.pose.pitch - control.pose.pitch) < 0.03)
    for _ in 0..<48 { motion.step(.zero, 0, dt, false) }
    precondition(motion.pose.left == 0 && motion.pose.right == 0)
  }

  let directions: [(Double, Double)] = [
    (0, -1), (1, -1), (1, 0), (1, 1),
    (0, 1), (-1, 1), (-1, 0), (-1, -1),
  ]
  for hz in [60.0, 120.0] {
    let dt = 1 / hz
    for (x, y) in directions {
      let length = hypot(x, y)
      let vx = x / length
      let vy = y / length
      for button in [1, 2] {
        var motion = Motion()
        for _ in 0..<4 {
          motion.step(CGPoint(x: motion.last.x + vx * 2, y: motion.last.y + vy * 2), 0, dt, false)
        }
        for _ in 0..<Int(0.4 * hz) { motion.step(motion.last, 0, dt, false) }
        let expectedYaw = atan2(vx, -vy)
        precondition(
          angleDifference(motion.pose.yaw, expectedYaw) < 0.4,
          "A short movement must establish the intended heading")
        var control = motion
        motion.mouseDown(button)
        var peak = 0.0
        var previous = 0.0
        var retracting = false
        var retractionSteps = 0
        var largestRetraction = 0.0
        for i in 0..<Int(0.8 * hz) {
          let distance = i < Int(0.2 * hz) ? 24 * dt : 0
          let point = CGPoint(x: motion.last.x + vx * distance, y: motion.last.y + vy * distance)
          motion.step(point, 0, dt, false)
          control.step(point, 0, dt, false)
          precondition(
            angleDifference(motion.pose.yaw, control.pose.yaw) < 0.03,
            "Click must preserve the current heading")
          precondition(
            abs(motion.pose.pitch - control.pose.pitch) < 0.03,
            "Click must preserve the current tilt")
          let amount = button == 1 ? motion.pose.left : motion.pose.right
          let other = button == 1 ? motion.pose.right : motion.pose.left
          precondition(other == 0, "Only the clicked paw should move")
          peak = max(peak, amount)
          if peak > 0.99 && amount < previous - 0.00001 { retracting = true }
          if retracting {
            precondition(amount <= previous + 0.00001, "The paw must retract without reversing")
            let drop = previous - amount
            if drop > 0.00001 { retractionSteps += 1 }
            largestRetraction = max(largestRetraction, drop)
          }
          previous = amount
        }
        precondition(peak > 0.99, "A click between frames must fully extend the paw")
        precondition(
          retractionSteps >= 6 && largestRetraction < 0.15,
          "The paw must return smoothly over multiple frames")
        precondition(previous == 0, "The paw must return to rest")
      }
    }
  }
  print("Press clips passed")
}

func testPlacement() {
  for width in [44.0, 62, 86] {
    for i in 0..<16 {
      let angle = Double(i) * Double.pi / 8
      let dx = cos(angle)
      let dy = sin(angle)
      var motion = Motion()
      var placement = Placement()
      let screen = CGRect(x: -1440, y: -960, width: 1440, height: 960)
      let point = CGPoint(x: -710.5, y: -420.5)
      for _ in 0..<90 {
        let next = CGPoint(x: motion.last.x + dx * 3, y: motion.last.y - dy * 3)
        motion.step(next, 0, 1 / 120, false)
        let previous = placement.angle
        placement.step(
          motion: motion, point: point, screen: screen, width: width, dt: 1 / 120, reduced: false)
        precondition(cos(placement.angle - previous) > 0.99)
        precondition(!placement.frame(at: point).contains(point))
      }
      precondition(placement.offset.x * dx + placement.offset.y * dy < -0.57, "Must trail movement")
      motion.mouseDown(1)
      for _ in 0..<60 { motion.step(motion.last, 1, 1 / 120, false) }
      for x in [screen.minX, screen.midX, screen.maxX - 0.5] {
        for y in [screen.minY, screen.midY, screen.maxY - 0.5] {
          let edge = CGPoint(x: x, y: y)
          placement.step(
            motion: motion, point: edge, screen: screen, width: width, dt: 1 / 60, reduced: false)
          let center = CGPoint(x: x + placement.offset.x * width, y: y - placement.offset.y * width)
          precondition(screen.insetBy(dx: width * 0.45, dy: width * 0.45).contains(center))
          precondition(!placement.frame(at: edge).contains(edge))
        }
      }
    }
  }
  print("Trailing and corner tests passed")
}
