import CoreGraphics
import Darwin

func testCaptureDetection() {
  let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
  let second = CGRect(x: -1280, y: 0, width: 1280, height: 800)
  let layer = Int(CGWindowLevelForKey(.screenSaverWindow))
  func matches(
    _ bounds: CGRect, _ level: Int, _ pid: pid_t = 123,
    _ bundle: String? = "org.example.capture"
  ) -> Bool {
    isCaptureOverlay(
      CaptureWindowMetadata(
        bounds: bounds, layer: level, ownerPID: pid,
        ownerBundle: bundle),
      displays: [screen, second], ownPID: 55)
  }
  precondition(matches(screen, layer))
  precondition(matches(second.insetBy(dx: 1, dy: 1), layer + 1))
  precondition(!matches(screen, 0))
  precondition(matches(screen, layer + 101))
  precondition(!matches(CGRect(x: 0, y: 0, width: 400, height: 400), layer))
  precondition(!matches(screen, layer, 55))
  precondition(!matches(screen, layer, 123, "com.apple.ScreenSaver.Engine"))
  precondition(!matches(screen, layer, 123, "org.example.screensaver"))
  precondition(!matches(screen, layer, 123, nil))
  precondition(
    !isCaptureOverlay(
      CaptureWindowMetadata(
        bounds: screen, layer: layer,
        ownerPID: 123, ownerBundle: "org.example.capture"), displays: [], ownPID: 55))
  print("Capture detection tests passed")
}
