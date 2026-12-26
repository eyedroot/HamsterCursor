import AppKit
import QuartzCore

private enum HamsterSize: Int, CaseIterable {
  case small = 44
  case regular = 62
  case large = 86

  var title: String {
    switch self {
    case .small: return "작게"
    case .regular: return "보통"
    case .large: return "크게"
    }
  }

  static func fromStored(_ value: Int) -> HamsterSize {
    switch value {
    case 38: return .small
    case 54: return .regular
    case 76: return .large
    default: return HamsterSize(rawValue: value) ?? .regular
    }
  }
}

final class HamsterView: NSView {
  let restFrames = RestFrames()
  var motion = Motion()
  var coat = Coat.honey
  var size = Double(HamsterSize.regular.rawValue)
  var placement = Placement()
  var drawCount = 0
  override var isFlipped: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    drawCount += 1
    c.clear(bounds)
    drawCompanion(
      c, motion: motion, placement: placement, width: size, anchor: placement.anchor, coat: coat,
      cache: restFrames)
  }
}

final class HamsterCursor: NSObject, NSApplicationDelegate {
  let panel = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: Placement.side, height: Placement.side),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let hamster = HamsterView()
  let prefs = UserDefaults.standard
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var paused = false
  var suspended = false
  lazy var captureGuard = CaptureGuard { [weak self] active in
    guard let self else { return }
    if active { self.stop() } else { self.start() }
    self.menu()
    if self.testing {
      print(
        "capture guard", active, "overlay", self.panel.isVisible, "cursor",
        self.cursor.visible as Any)
    }
  }
  let cursor = CursorControl()
  var link: CADisplayLink?
  var monitor: Any?
  var localPress: Any?
  var lastTick = 0.0
  var lastDraw = 0.0
  var screen: NSScreen?
  var reduced = false
  var probe: NSWindow?
  let backgroundTest = CommandLine.arguments.contains("--background-test")
  var testing: Bool { backgroundTest || CommandLine.arguments.contains("--probe") }
  var previousMask = 0
  var moved = false
  var slept = false
  var reportTime = 0.0
  private var captured = Set<String>()

  private func recordPose(_ name: String) {
    guard let path = ProcessInfo.processInfo.environment["HAMSTER_POSE_DIR"],
      captured.insert(name).inserted,
      let rep = hamster.bitmapImageRepForCachingDisplay(in: hamster.bounds)
    else { return }
    hamster.cacheDisplay(in: hamster.bounds, to: rep)
    let target = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
    try? rep.representation(using: .png, properties: [:])?.write(to: target)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    hamster.coat = Coat(rawValue: prefs.integer(forKey: "coat")) ?? .honey
    let width = prefs.integer(forKey: "size")
    hamster.size = Double(HamsterSize.fromStored(width).rawValue)
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.sharingType = .none
    panel.level = .init(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    panel.contentView = hamster
    status.button?.toolTip = "햄스터 커서"
    menu()
    if backgroundTest {
      print("before hide", cursor.visible as Any, "reduced", reduced)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        let view = self.hamster
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds),
          let destination = ProcessInfo.processInfo.environment["HAMSTER_TEST_PNG"]
        {
          view.cacheDisplay(in: view.bounds, to: rep)
          try? rep.representation(using: .png, properties: [:])?.write(
            to: URL(fileURLWithPath: destination))
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
        self.status.menu?.performActionForItem(at: 0)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        print("paused", self.paused, self.cursor.visible as Any)
        self.status.menu?.performActionForItem(at: 0)
        print("resumed", !self.paused, self.cursor.visible as Any)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
        self.stop()
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
        print("restored", self.cursor.visible as Any)
        NSApp.terminate(nil)
      }
    } else if testing {
      showProbe()
    }
    captureGuard.start()
    start()
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
    ] {
      workspace.addObserver(self, selector: #selector(suspend), name: name, object: nil)
    }
    for name in [
      NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      workspace.addObserver(self, selector: #selector(resume), name: name, object: nil)
    }
    workspace.addObserver(
      self, selector: #selector(accessibility),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
  }

  @objc func accessibility() { reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  @objc func refresh() { screen = nil }
  @objc func suspend() {
    suspended = true
    stop()
  }
  @objc func resume() {
    suspended = false
    start()
  }
  @objc func start() {
    guard !suspended, !captureGuard.active, !paused, link == nil else { return }
    accessibility()
    let point = NSEvent.mouseLocation
    hamster.motion.last = point
    screen = nil
    lastTick = CACurrentMediaTime()
    update()
    panel.orderFrontRegardless()
    panel.displayIfNeeded()
    cursor.hide()
    let timer = hamster.displayLink(target: self, selector: #selector(update))
    let maximum = Float(max(60, NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60))
    timer.preferredFrameRateRange = CAFrameRateRange(
      minimum: min(60, maximum), maximum: maximum, preferred: maximum)
    timer.add(to: .main, forMode: .common)
    link = timer
    let presses: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    localPress = NSEvent.addLocalMonitorForEvents(matching: presses) { [weak self] event in
      self?.press(event)
      return event
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: presses.union(.scrollWheel)) {
      [weak self] e in
      if e.type != .scrollWheel {
        self?.press(e)
        return
      }
      guard let self, e.momentumPhase.isEmpty, abs(e.scrollingDeltaY) >= 1 else { return }
      self.hamster.motion.spin(e.scrollingDeltaY)
    }
  }
  private func press(_ event: NSEvent) {
    guard (0...2).contains(event.buttonNumber) else { return }
    hamster.motion.mouseDown(1 << event.buttonNumber)
    if testing { print("press received", event.buttonNumber) }
  }

  @objc func stop() {
    cursor.restore()
    link?.invalidate()
    link = nil
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if let localPress { NSEvent.removeMonitor(localPress) }
    localPress = nil
    panel.orderOut(nil)
  }
  func applicationWillTerminate(_ notification: Notification) {
    suspended = true
    captureGuard.stop()
    stop()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    status.button?.performClick(nil)
    return true
  }
  @objc func update() {
    cursor.maintain()
    let now = CACurrentMediaTime()
    let point = NSEvent.mouseLocation
    let mask = NSEvent.pressedMouseButtons & 7
    let changed = point != hamster.motion.last
    let dt = max(0.001, min(0.08, now - lastTick))
    lastTick = now
    hamster.motion.step(point, mask, dt, reduced)
    if testing {
      if now - reportTime > 1 {
        reportTime = now
        print(
          "active", NSApp.isActive, "cursor visible", cursor.visible as Any, "overlay",
          panel.isVisible, "drawn", hamster.drawCount, "size", hamster.size)
      }
      if changed && !moved {
        print("motion")
        moved = true
      }
      if mask != previousMask {
        print("buttons", mask)
        previousMask = mask
      }
      if hamster.motion.pose.sleep > 0.9 && !slept {
        print("sleep")
        slept = true
      }
    }
    if !changed && hamster.motion.idle > 1 && abs(hamster.motion.roll) < 0.001
      && now - lastDraw < (hamster.motion.pose.sleep > 0.999 ? 1 / 16.0 : 1 / 30.0) && screen != nil
    {
      return
    }
    lastDraw = now
    if screen?.frame.contains(point) != true {
      screen = NSScreen.screens.first { $0.frame.contains(point) }
    }
    guard let frame = screen?.frame else { return }
    let previousAnchor = hamster.placement.anchor
    hamster.placement.step(
      motion: hamster.motion, point: point, screen: frame, width: hamster.size, dt: dt,
      reduced: reduced)
    let origin = hamster.placement.frame(at: point).origin
    let changingSide = previousAnchor != hamster.placement.anchor
    if origin != panel.frame.origin { panel.setFrameOrigin(origin) }
    hamster.needsDisplay = true
    if changingSide { panel.displayIfNeeded() }
    if testing {
      precondition(!panel.frame.contains(point), "Pointer overlaps overlay")
      let p = hamster.motion.pose
      if p.running > 0.8 && abs(p.yaw) > 2.85 { recordPose("back") }
      if p.tumble == 0 && p.yaw < -1.0 && p.stride > 0.1 { recordPose("left") }
      if p.tumble == 0 && p.yaw > 1.0 && p.stride > 0.1 { recordPose("right") }
      if p.left > 0.96 { recordPose("paw-left") }
      if p.right > 0.96 { recordPose("paw-right") }
      if abs(p.tumble - .pi) < 0.17 { recordPose("roll") }
    }
  }

  func menu() {
    status.button?.image = NSImage(
      systemSymbolName: paused ? "pause.circle" : "pawprint.fill",
      accessibilityDescription: "햄스터 커서")
    let menu = NSMenu()
    func item(_ title: String, _ tag: Int, _ on: Bool = false) {
      let i = menu.addItem(
        withTitle: title, action: #selector(selectItem(_:)), keyEquivalent: tag == 99 ? "q" : "")
      i.target = self
      i.tag = tag
      i.state = on ? .on : .off

    }
    menu.autoenablesItems = false
    item(paused ? "햄스터 커서 다시 시작" : "햄스터 커서 일시 정지", 1)

    if !paused {
      item(captureGuard.timedHide ? "캡처용 숨김 취소" : "캡처용으로 10초 숨기기", 2)
    }
    menu.addItem(.separator())
    for (index, title) in ["골든", "코코아", "스노우"].enumerated() {
      item(title, 10 + index, hamster.coat.rawValue == index)
    }
    menu.addItem(.separator())
    for size in HamsterSize.allCases {
      item(size.title, size.rawValue, hamster.size == Double(size.rawValue))
    }
    menu.addItem(.separator())
    item("햄스터 커서 종료", 99)
    status.menu = menu
  }
  @objc func selectItem(_ sender: NSMenuItem) {
    switch sender.tag {
    case 1:
      paused.toggle()
      if paused { stop() } else { start() }
    case 2:
      if captureGuard.timedHide {
        captureGuard.cancelTimedHide()
      } else {
        captureGuard.hideForCapture(seconds: 10)
      }
    case 10...12:
      hamster.coat = Coat(rawValue: sender.tag - 10)!
      prefs.set(hamster.coat.rawValue, forKey: "coat")
    case let tag where HamsterSize(rawValue: tag) != nil:
      hamster.size = Double(tag)
      prefs.set(tag, forKey: "size")
    case 99: NSApp.terminate(nil)
    default: break
    }
    menu()
  }
  func showProbe() {
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 220), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    w.title = "HamsterCursor Test"
    w.center()
    let b = NSButton(title: "Click", target: self, action: #selector(hit))
    b.frame = NSRect(x: 60, y: 80, width: 300, height: 60)
    w.contentView?.addSubview(b)
    w.makeKeyAndOrderFront(nil)
    w.isReleasedWhenClosed = false
    probe = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 18) {
      self.stop()
      print("restored", self.cursor.visible as Any)
      NSApp.terminate(nil)
    }
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func hit(_ sender: NSButton) {
    sender.title = "Passed"
    print("button passed")
  }
}

if CommandLine.arguments.contains("--size-test") {
  precondition(HamsterSize.allCases.map(\.rawValue) == [44, 62, 86])
  for (old, expected) in [(38, 44), (54, 62), (76, 86)] {
    precondition(HamsterSize.fromStored(old).rawValue == expected)
  }
  for size in HamsterSize.allCases {
    precondition(HamsterSize.fromStored(size.rawValue) == size)
  }
  precondition(HamsterSize.fromStored(0) == .regular)
  testPlacement()
  print("Size and window picker tests passed")
  exit(0)
}
let app = NSApplication.shared
if CommandLine.arguments.count >= 3 && CommandLine.arguments[1] == "--icon" {
  exportIcon(CommandLine.arguments[2])
  exit(0)
}
if CommandLine.arguments.contains("--test") {
  testCaptureDetection()
  testHeading()
  testPressClips()
  testSoftMotion()
  testCoatEdges()
  testAnimation()
  exit(0)
}
let _ = CoatRenderer.shared
let delegate = HamsterCursor()
app.delegate = delegate
app.run()
