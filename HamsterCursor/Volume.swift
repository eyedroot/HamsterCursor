import AppKit
import simd

private typealias V = SIMD3<Float>
private let vanilla = V(1, 0.965, 0.868)
private let rose = V(1, 0.63, 0.53)
private let cocoa = V(0.25, 0.12, 0.15)

private struct Fur {
  let main: V
  let patch: V
  init(_ coat: Coat) {
    switch coat {
    case .honey:
      main = V(1, 0.68, 0.29)
      patch = V(0.88, 0.43, 0.15)
    case .cocoa:
      main = V(0.65, 0.48, 0.43)
      patch = V(0.46, 0.31, 0.31)
    case .snow:
      main = V(0.9, 0.89, 0.92)
      patch = V(0.67, 0.66, 0.76)
    }
  }
  func pigment(_ n: V) -> V {
    let x = abs(n.x)
    let belly = n.y + n.z * 0.65 - 0.52
    let blaze = max(0, 1 - x * 3.3)
    let border = belly + blaze * blaze * 0.59 + 0.10 * max(0, 1 - abs(x - 0.62) * 5)
    if border > 0 { return vanilla }
    if n.z < -0.35 && x < (0.16 + 0.05 * n.y) * (1 - abs(n.y)) { return patch }
    return main
  }
}

private enum Surface {
  case fur, velvet, glass, shine
}

private struct Studio {
  let count: Int
  let rot: simd_float3x3
  let fur: Fur
  var depth: [Float]
  var pixels: [UInt32]
  let scale: Float
  let origin: V
  init(_ p: Pose, _ coat: Coat, _ resolution: Int) {
    count = resolution
    pixels = Array(repeating: 0, count: count * count)
    depth = Array(repeating: -200, count: count * count)
    let turn = simd_quatf(angle: Float(p.yaw), axis: V(0, 1, 0))
    let nod = simd_quatf(angle: -Float(p.pitch), axis: V(1, 0, 0))
    let axis = V(-Float(p.axisY), Float(p.axisX), 0)
    let roll = simd_quatf(
      angle: Float(p.tumble),
      axis: simd_length_squared(axis) > 0.001 ? simd_normalize(axis) : V(0, 1, 0))
    rot = simd_float3x3(roll * nod * turn)
    fur = Fur(coat)
    scale = Float(resolution) / 128
    origin = V(64, 66 + Float(p.sleep) * 12 - Float(abs(sin(p.phase)) * p.stride) * 3, 0)
  }
  static func pixel(_ rgb: V) -> UInt32 {
    let a = simd_clamp(rgb * 255, V.zero, V(repeating: 255))
    return 0xff00_0000 | UInt32(a.x) | UInt32(a.y) << 8 | UInt32(a.z) << 16
  }

  // Intersect orthographic camera rays with each rotated ellipsoid in its unit sphere coordinates.
  mutating func ellipsoid(_ center: V, _ radius: V, _ color: V, _ surface: Surface = .velvet) {
    let o = origin + rot * center
    let inverse = rot.transpose
    let u = inverse.columns.0 / radius
    let v = inverse.columns.1 / radius
    let w = inverse.columns.2 / radius
    let a = simd_dot(w, w)
    let extent = radius.max()
    let x0 = max(0, Int((o.x - extent) * scale))
    let x1 = min(count, Int((o.x + extent) * scale) + 1)
    let y0 = max(0, Int((o.y - extent) * scale))
    let y1 = min(count, Int((o.y + extent) * scale) + 1)
    guard x1 > x0 && y1 > y0 else { return }
    for j in y0..<y1 {
      let row = v * ((Float(j) + 0.5) / scale - o.y)
      for i in x0..<x1 {
        let k = j * count + i
        let q = row + u * ((Float(i) + 0.5) / scale - o.x)
        let b = simd_dot(q, w)
        let disc = b * b - a * (simd_dot(q, q) - 1)
        if disc < 0 { continue }
        let z = (sqrt(disc) - b) / a
        if o.z + z <= depth[k] { continue }
        depth[k] = o.z + z
        let hit = q + w * z
        let normal = rot * simd_normalize(hit / radius)
        let key = simd_dot(normal, V(-0.44, -0.66, 0.61))
        let rim = max(0, 1 - normal.z)
        let albedo = surface == .fur ? fur.pigment(hit) : color
        let wrap = max(-0.55, key)
        var rgb = albedo * (0.72 + 0.35 * wrap) + V(0.122, 0.043, 0.019) * (1 - wrap)
        if surface == .fur {
          let soft = max(0, 1 - abs(abs(hit.x) - 0.32) * 2.7)
          let contact = max(0, 1 - abs(hit.y - 0.38) * 3.4)
          if hit.z > 0.4 { rgb *= 1 - 0.17 * contact * soft }
        }
        rgb += V(0.31, 0.26, 0.2) * (rim * rim)
        if normal.z < 0.37 { rgb *= 0.46 + normal.z * 1.45 }
        if surface == .glass {
          rgb = cocoa * (0.64 + max(0, normal.y) * 0.9)
          if simd_length_squared(normal - V(-0.32, -0.43, 0.84)) < 0.084
            || simd_length_squared(normal - V(0.38, 0.35, 0.86)) < 0.018
          {
            rgb = V(repeating: 1)
          }
        } else if surface == .shine {
          rgb = color
        }
        pixels[k] = Self.pixel(rgb)
      }
    }
  }

  mutating func paint(_ p: Pose) {
    let nap = Float(p.sleep)
    let blink = Float(max(p.blink, p.sleep))
    let run = Float(sin(p.phase) * p.stride)
    let tuck = Float(abs(sin(p.tumble / 2)))
    let breath = Float(sin(p.time * 3)) * (0.6 + nap * 0.8)
    let r = V(48 + nap * 3, 46 - nap * 13 + breath + Float(p.stretch) * 3, 45)
    ellipsoid(.zero, r, fur.main, .fur)
    ellipsoid(V(0, 17, -41), V(9, 9, 9), vanilla)
    func face(_ x: Float, _ y: Float, _ extra: Float = 0) -> V {
      V(x, y, r.z * sqrt(max(0, 1 - (x * x) / (r.x * r.x) - (y * y) / (r.y * r.y))) + extra)
    }
    for s: Float in [-1, 1] {
      let ear = V(s * 30, -r.y * 0.77 + tuck * 5 + run * s * 1.8, 2)
      ellipsoid(ear, V(14, 14, 9), fur.main)
      ellipsoid(ear + V(0, 0, 6), V(9, 9, 4), rose)
      let foot = V(s * 19 + run * 6, 42 + run * s * 4 - nap * 14 - tuck * 9, 8)
      ellipsoid(foot, V(9, 6, 10), rose)
      let x = s * 29
      ellipsoid(face(x, 6, -2), V(14, 11, 9), vanilla)
      ellipsoid(face(x, 5, 6.7), V(6.4, 3.4, 1.2), rose)
      let eyeX = s * 19 + Float(p.gazeX) * 2.4
      let eyeY = -7 + Float(p.gazeY) * 2.5
      if blink > 0.8 {
        for j in -5...5 {
          let k = Float(j)
          ellipsoid(face(eyeX + k, eyeY + 1 - k * k * 0.074, 0.5), V(1.4, 1.4, 1.4), cocoa)
        }
      } else {
        ellipsoid(face(eyeX, eyeY, 0.5), V(6.6, 8 * (1 - blink), 5.4), cocoa, .glass)
      }
      let lift = Float(s < 0 ? p.left : p.right)
      let pawX = s * (11 + lift * 13)
      let pawY = 21 + run * s * 4 - lift * 17 - nap * 3
      ellipsoid(face(pawX, pawY, 1 + lift * 9), V(6.3, 7.6 + lift * 2, 6), V(1, 0.71, 0.53))
      if lift > 0.2 {
        ellipsoid(face(pawX, pawY, 7 + lift * 9), V(3.4, 3.0, 1.1), rose)
      }
      for j in 0...8 {
        let u = Float(j) / 8
        ellipsoid(face(s * u * 6, 4 + sin(u * Float.pi) * 2, 1), V(1.1, 1.1, 1.2), cocoa)
      }
    }
    ellipsoid(face(0, 1, 2), V(4.2, 2.8, 3), V(0.62, 0.24, 0.21))
    ellipsoid(face(-1, 0, 4.6), V(1.2, 0.6, 0.6), vanilla, .shine)
  }

  mutating func image() -> CGImage {
    let span = max(1, Int(1.65 * scale))
    let edge = Self.pixel(V(1, 0.99, 0.94))
    for j in span..<(count - span) {
      for i in span..<(count - span) {
        let k = j * count + i
        if depth[k] > -200 { continue }
        if depth[k - span] > -200 || depth[k + span] > -200 || depth[k - count * span] > -200
          || depth[k + count * span] > -200
        {
          pixels[k] = edge
        }
      }
    }
    let data = pixels.withUnsafeBytes { Data($0) }
    return CGImage(
      width: count, height: count, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: count * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)!
  }
}

final class RestFrames {
  var frames: [Int: CGImage] = [:]
  var resolution = 0
  var coat = Coat.honey
  var heading = SIMD4<Double>(repeating: 0)
}

func drawHamster(_ c: CGContext, _ p: Pose, _ coat: Coat, cache: RestFrames? = nil) {
  let pixels = Int(hypot(c.ctm.a, c.ctm.b) * 128)
  let resolution = cache == nil ? min(512, max(132, Int(Double(pixels) * 1.6))) : max(96, pixels)
  var pose = p
  var index: Int?
  if let cache {
    let heading = SIMD4(p.yaw, p.pitch, p.gazeX, p.gazeY)
    if cache.coat != coat || cache.resolution != resolution
      || simd_distance(cache.heading, heading) > 0.0005
    {
      cache.heading = heading
      cache.frames.removeAll()
      cache.resolution = resolution
      cache.coat = coat
    }
    if (p.sleep > 0.999 || p.sleep < 0.001 && p.blink == 0) && p.tumble == 0 && p.stride < 0.001
      && p.running < 0.001
      && p.left + p.right < 0.001 && p.stretch < 0.001
      && abs(p.earFlex) + abs(p.jiggle) + abs(p.cheekLag) < 0.001
    {
      let sample = round(sin(p.time * 3) * 10)
      index = Int(sample) + (p.sleep > 0.5 ? 21 : 0)
      pose.time = asin(sample / 10) / 3
    }
  }
  let image: CGImage
  if let index, let cached = cache?.frames[index] {
    image = cached
  } else {
    if let shaded = CoatRenderer.shared?.render(pose, coat, resolution) {
      image = shaded
    } else {
      var studio = Studio(pose, coat, resolution * 2)
      studio.paint(pose)
      image = studio.image()
    }
    if let index { cache?.frames[index] = image }
  }
  c.saveGState()
  c.translateBy(x: 0, y: 128)
  c.scaleBy(x: 1, y: -1)
  c.interpolationQuality = .high
  c.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 128))
  c.restoreGState()
}
