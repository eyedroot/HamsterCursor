import AppKit

struct Motion {
  var pose = Pose()
  var facing = 1.0
  private(set) var heading = CGPoint(x: -1, y: 0)
  private var recentTravel = CGPoint.zero
  private var stillTime = 0.0
  var roll = 0.0
  var last = CGPoint.zero
  var idle = 0.0
  private(set) var follow = CGPoint.zero
  private var buttons = 0
  private var leftPaw = PawStroke()
  private var rightPaw = PawStroke()
  private var pendingPress = 0

  mutating func mouseDown(_ mask: Int) {
    pendingPress |= mask & 7
  }
  private var horizontal = 0.0
  private var wake = -10.0
  private var targetRoll = 0.0
  private var rollAge = 0.0
  private var reversals = 0
  private var lastTurn = -10.0
  private var gazeVelocityX = 0.0
  private var tumbleAge = 0.0
  private var tumbling = false
  private var tumbleArmed = true
  private var lastTumble = -10.0
  private var earVelocity = 0.0
  private var jiggleVelocity = 0.0
  private var cheekVelocity = 0.0
  private var wasTumbling = false

  private func spring(
    _ position: inout Double, _ velocity: inout Double, _ target: Double,
    _ frequency: Double, _ damping: Double, _ dt: Double
  ) {
    let omega = frequency * sqrt(1 - damping * damping)
    let decay = exp(-damping * frequency * dt)
    let offset = position - target
    let sine = sin(omega * dt)
    let cosine = cos(omega * dt)
    let nextPosition =
      decay * (offset * cosine + (velocity + damping * frequency * offset) / omega * sine)
    let nextVelocity =
      decay
      * (velocity * cosine - (damping * frequency * velocity + frequency * frequency * offset)
        / omega * sine)
    position = target + nextPosition
    velocity = nextVelocity
  }

  func offset(for width: Double) -> CGPoint {
    let limit = 0.18 * width
    let weight = limit / hypot(limit, hypot(follow.x, follow.y))
    return CGPoint(x: follow.x * weight, y: follow.y * weight)
  }

  mutating func spin(_ direction: Double) {
    if targetRoll == 0 {
      rollAge = 0
      targetRoll = direction.sign == .minus ? -2 * .pi : 2 * .pi
    }
  }

  mutating func step(_ point: CGPoint, _ mask: Int, _ dt: Double, _ reduced: Bool) {
    let dx = point.x - last.x
    let dy = point.y - last.y
    last = point
    let d = hypot(dx, dy)
    if reduced || d > 180 {
      follow = .zero
    } else {
      let decay = exp(-dt / 0.029)
      follow.x = (follow.x - dx) * decay
      follow.y = (follow.y + dy) * decay
    }
    let speed = min(1, d / dt / 1150)
    let ease = 1 - exp(-dt * 16)
    pose.time += dt
    let newButtons = pendingPress | (mask & ~buttons & 7)
    pendingPress = 0
    if newButtons & 5 != 0 { leftPaw.press() }
    if newButtons & 6 != 0 { rightPaw.press() }
    leftPaw.advance(dt, held: mask & 5 != 0, reduced: reduced)
    rightPaw.advance(dt, held: mask & 6 != 0, reduced: reduced)
    pose.left = leftPaw.amount
    pose.right = rightPaw.amount
    let strike = max(pose.left, pose.right)
    if d > 0 || mask != 0 || newButtons != 0 {
      if pose.sleep > 0.6 && idle > 4 { wake = pose.time }
      idle = 0
    } else {
      idle += dt
    }
    horizontal = horizontal * exp(-dt * 9) + dx
    if horizontal * facing > 6 {
      facing *= -1
      reversals = pose.time - lastTurn < 0.24 ? reversals + 1 : 1
      lastTurn = pose.time
      if reversals >= 5 {
        spin(facing)
        reversals = 0
      }
    }
    if d > 0 {
      if stillTime > 0.09 { recentTravel = .zero }
      let memory = exp(-dt * 21 - d / 20)
      recentTravel.x = recentTravel.x * memory + dx
      recentTravel.y = recentTravel.y * memory - dy
      let travel = hypot(recentTravel.x, recentTravel.y)
      if travel > 1.25 {
        heading = CGPoint(x: recentTravel.x / travel, y: recentTravel.y / travel)
      }
      stillTime = 0
    } else {
      stillTime += dt
    }
    if reduced {
      roll = 0
      targetRoll = 0
    }
    if targetRoll != 0 {
      rollAge += dt
      let u = min(1, rollAge / 0.63)
      roll = targetRoll * u * u * (3 - 2 * u)
      if u == 1 {
        roll = 0
        targetRoll = 0
      }
    }
    let velocityX = Double(dx) / max(0.001, dt)
    let velocityY = -Double(dy) / max(0.001, dt)
    let velocity = hypot(velocityX, velocityY)
    let previousGazeX = gazeVelocityX
    let gazeEase = 1 - exp(-dt * 9)
    gazeVelocityX += (max(-1, min(1, velocityX / 400)) - gazeVelocityX) * gazeEase

    if reduced {
      tumbling = false
      tumbleArmed = false
      pose.tumble = 0
      pose.yaw = 0
      pose.pitch = 0
      pose.gazeX = 0
      pose.gazeY = 0
    } else {
      if velocity < 230 { tumbleArmed = true }
      if strike == 0 && tumbleArmed && !tumbling && abs(velocityX) > 1700
        && abs(velocityY) < abs(velocityX) * 0.55
        && pose.time - lastTumble > 0.9
      {
        tumbling = true
        tumbleArmed = false
        tumbleAge = 0
        lastTumble = pose.time
        pose.axisX = velocityX / velocity
        pose.axisY = velocityY / velocity
      }
      if tumbling {
        tumbleAge += dt * (strike > 0 ? 3.8 : 1.0)
        let progress = min(1, tumbleAge / 0.70)
        pose.tumble =
          2 * .pi * progress * progress * progress * (progress * (progress * 6 - 15) + 10)
        if progress >= 1 {
          tumbling = false
          pose.tumble = 0
        }
      }
      let settle = min(1, max(0, (stillTime - 1.4) / 1.3))
      let willRun = stillTime < 0.075 && (d > 0 || pose.stride > 0.02) && !tumbling
      let runningTarget = willRun ? 1.0 : 0.0
      pose.running +=
        (runningTarget - pose.running) * (1 - exp(-dt * (runningTarget > 0 ? 24 : 15)))
      let side = abs(heading.x)
      let compass = atan2(heading.x, heading.y)
      let presentation = 0.22 + 0.28 * settle + 0.13 * pose.sleep
      let target = compass - heading.x * presentation
      let turn = target - pose.yaw
      let delta = atan2(sin(turn), cos(turn))
      let next = pose.yaw + delta * (1 - exp(-dt * 20))
      pose.yaw = atan2(sin(next), cos(next))
      let overhead = (0.27 + max(0, -heading.y) * 0.36 + 0.11 * abs(heading.y)) * pose.running
      let inclination =
        overhead + (1 - pose.running) * (0.14 + max(0, -heading.y) * 0.30) * (1 - 0.7 * side)
      pose.pitch += (inclination - pose.pitch) * (1 - exp(-dt * 19))
      pose.gazeX += (heading.x - pose.gazeX) * (1 - exp(-dt * 33))
      pose.gazeY += (heading.y - pose.gazeY) * (1 - exp(-dt * 33))
    }
    if reduced {
      pose.earFlex = 0
      pose.jiggle = 0
      pose.cheekLag = 0
      earVelocity = 0
      jiggleVelocity = 0
      cheekVelocity = 0
      wasTumbling = false
    } else {
      if newButtons != 0 {
        let direction = newButtons & 2 != 0 ? -1.0 : 1.0
        earVelocity += direction * 0.35
        cheekVelocity += direction * 0.7
        jiggleVelocity -= 2.0
      }
      if wasTumbling && !tumbling {
        jiggleVelocity -= 3.2
        earVelocity += pose.axisX * 0.55
        cheekVelocity += pose.axisX * 0.9
      }
      let gazeChange = gazeVelocityX - previousGazeX
      jiggleVelocity -= min(0.6, abs(gazeChange) * 0.4)
      spring(&pose.earFlex, &earVelocity, -gazeVelocityX * 0.055, 15, 0.58, dt)
      spring(&pose.jiggle, &jiggleVelocity, 0, 15, 0.5, dt)
      spring(&pose.cheekLag, &cheekVelocity, -gazeVelocityX * 0.13, 13, 0.65, dt)
      pose.earFlex = max(-0.20, min(0.20, pose.earFlex))
      pose.jiggle = max(-1, min(1, pose.jiggle))
      pose.cheekLag = max(-1, min(1, pose.cheekLag))
      wasTumbling = tumbling
    }
    pose.speed += (speed - pose.speed) * ease
    pose.stride += (min(1, speed * 7) - pose.stride) * ease
    let cadence = 1.6 + 2.5 * sqrt(pose.speed)
    pose.phase += dt * 2 * .pi * cadence * min(1, pose.running * 2 + pose.stride)
    pose.sleep += ((idle > 5 ? 1.0 : 0.0) - pose.sleep) * (1 - exp(-dt * (idle > 5 ? 2 : 14)))
    pose.stretch = reduced ? 0 : sin(min(1, (pose.time - wake) / 0.65) * .pi)
    let blinkPhase = pose.time.truncatingRemainder(dividingBy: 3.71)
    pose.blink = max(0, 1 - abs(blinkPhase - 2.1) / 0.095)
    buttons = mask
    if reduced {
      pose.running = 0
      pose.stride = 0
      pose.speed = 0
    }
  }
}
