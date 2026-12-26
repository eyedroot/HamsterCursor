import AppKit
import Metal
import simd

final class CoatRenderer {
  static let shared = CoatRenderer()
  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let draw: MTLComputePipelineState
  private let outline: MTLComputePipelineState
  private let resolve: MTLComputePipelineState
  private var colorBuffer: MTLBuffer?
  private var outlineBuffer: MTLBuffer?
  private var outputBuffer: MTLBuffer?

  private init?() {
    guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else {
      return nil
    }
    device = gpu
    self.queue = queue
    do {
      let sourceURL =
        Bundle.main.url(forResource: "Hamster", withExtension: "metal")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
          "Hamster.metal")
      let source = try String(contentsOf: sourceURL, encoding: .utf8)
      let library = try gpu.makeLibrary(source: source, options: nil)
      guard let shade = library.makeFunction(name: "shadeHamster"),
        let border = library.makeFunction(name: "outlineCoat"),
        let downsample = library.makeFunction(name: "finishCoat")
      else { return nil }
      draw = try gpu.makeComputePipelineState(function: shade)
      outline = try gpu.makeComputePipelineState(function: border)
      resolve = try gpu.makeComputePipelineState(function: downsample)
    } catch {
      NSLog("HamsterCursor: %@", String(describing: error))
      return nil
    }
  }

  func render(_ pose: Pose, _ coat: Coat, _ width: Int) -> CGImage? {
    let turn = simd_quatf(angle: Float(pose.yaw), axis: SIMD3(0, 1, 0))
    let nod = simd_quatf(angle: -Float(pose.pitch), axis: SIMD3(1, 0, 0))
    let axis = SIMD3<Float>(-Float(pose.axisY), Float(pose.axisX), 0)
    let roll = simd_quatf(
      angle: Float(pose.tumble),
      axis: simd_length_squared(axis) > 0.01 ? simd_normalize(axis) : SIMD3(0, 1, 0))
    let rotation = simd_float3x3(roll * nod * turn)
    let samples = width <= 128 ? 3 : 2
    let dim = samples * width
    let uniforms: [SIMD4<Float>] = [
      SIMD4(rotation.columns.0, 0), SIMD4(rotation.columns.1, 0), SIMD4(rotation.columns.2, 0),
      SIMD4(
        Float(dim), Float(coat.rawValue), Float(pose.sleep), Float(max(pose.blink, pose.sleep))),
      SIMD4(
        Float(sin(pose.phase) * pose.stride), Float(abs(sin(pose.tumble / 2))), Float(pose.stretch),
        Float(sin(pose.time * 3))),
      SIMD4(Float(pose.gazeX), Float(pose.gazeY), Float(pose.left), Float(pose.right)),
      SIMD4(Float(pose.earFlex), Float(pose.jiggle), Float(pose.cheekLag), Float(samples)),
      SIMD4(Float(pose.seed.x), Float(pose.seed.y), 0, 0),
      SIMD4(Float(pose.running), Float(sin(pose.phase)), Float(cos(pose.phase)), Float(pose.speed)),
    ]
    let bytes = width * width * 4
    if (colorBuffer?.length ?? 0) < dim * dim * 8 {
      outlineBuffer = device.makeBuffer(length: dim * dim * 8, options: .storageModePrivate)
      colorBuffer = device.makeBuffer(length: dim * dim * 8, options: .storageModePrivate)
    }
    if (outputBuffer?.length ?? 0) < bytes {
      outputBuffer = device.makeBuffer(length: bytes, options: .storageModeShared)
    }
    guard let command = queue.makeCommandBuffer(), let colorBuffer, let outlineBuffer,
      let outputBuffer
    else {
      return nil
    }
    for (pass, n) in [(draw, dim), (outline, dim), (resolve, width)] {
      guard let encoder = command.makeComputeCommandEncoder() else { return nil }
      encoder.setComputePipelineState(pass)
      uniforms.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
      encoder.setBuffer(pass === resolve ? outlineBuffer : colorBuffer, offset: 0, index: 1)
      if pass === outline { encoder.setBuffer(outlineBuffer, offset: 0, index: 2) }
      if pass === resolve { encoder.setBuffer(outputBuffer, offset: 0, index: 2) }
      encoder.dispatchThreads(
        MTLSize(width: n, height: n, depth: 1),
        threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
      encoder.endEncoding()
    }
    command.commit()
    command.waitUntilCompleted()
    guard command.status == .completed else { return nil }
    let rgba = Data(bytes: outputBuffer.contents(), count: bytes)
    return CGImage(
      width: width, height: width, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: rgba as CFData)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)
  }
}
