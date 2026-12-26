import AppKit
import CoreGraphics
import Darwin

struct CaptureWindowMetadata {
  let bounds: CGRect
  let layer: Int
  let ownerPID: pid_t
  let ownerBundle: String?
}

func isCaptureOverlay(_ window: CaptureWindowMetadata, displays: [CGRect], ownPID: pid_t) -> Bool {
  if window.ownerBundle == "com.apple.screencaptureui", window.layer > 0, window.bounds.width > 250,
    window.bounds.height > 30
  {
    return true
  }
  guard window.ownerPID > 0, window.ownerPID != ownPID,
    window.layer >= Int(CGWindowLevelForKey(.popUpMenuWindow)),
    let bundle = window.ownerBundle?.lowercased(), !bundle.isEmpty,
    !bundle.hasPrefix("com.apple."), !bundle.contains("screensaver"),
    !bundle.contains("screen-saver"), !bundle.contains("screenlock")
  else { return false }
  return displays.contains { display in
    display.width > 0 && display.height > 0 && abs(window.bounds.minX - display.minX) <= 2
      && abs(window.bounds.minY - display.minY) <= 2
      && abs(window.bounds.width - display.width) <= 2
      && abs(window.bounds.height - display.height) <= 2
  }
}

final class CaptureGuard {
  private let onChange: (Bool) -> Void
  private var timer: Timer?
  private var resumeTimer: Timer?
  var timedHide: Bool { resumeTimer != nil }

  func hideForCapture(seconds: TimeInterval) {
    resumeTimer?.invalidate()
    let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
      self?.resumeTimer = nil
      self?.refresh()
    }
    resumeTimer = t
    RunLoop.main.add(t, forMode: .common)
    refresh()
  }

  func cancelTimedHide() {
    resumeTimer?.invalidate()
    resumeTimer = nil
    refresh()
  }
  private var observer: NSObjectProtocol?
  private var overlay = false
  private var scanInFlight = false
  private var generation = 0
  private(set) var active = false

  init(onChange: @escaping (Bool) -> Void) {
    self.onChange = onChange
  }

  func start() {
    precondition(Thread.isMainThread)
    guard timer == nil else { return }
    generation += 1
    observer = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.refresh()
    }
    let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
      self?.refresh()
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
    refresh()
  }

  func stop() {
    precondition(Thread.isMainThread)
    generation += 1
    resumeTimer?.invalidate()
    resumeTimer = nil
    timer?.invalidate()
    timer = nil
    scanInFlight = false
    overlay = false
    if let observer {
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
      self.observer = nil
    }
    if active {
      active = false
      onChange(false)
    }
  }

  private func refresh() {
    precondition(Thread.isMainThread)
    let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    let isCaptureApp =
      bundle == "cc.ffitch.shottr" || bundle == "com.apple.screencaptureui"
      || bundle == "com.apple.screenshot.launcher"
    let next = timedHide || isCaptureApp || (hasScreenCaptureProcess() ?? false) || overlay
    if next != active {
      active = next
      onChange(next)
    }
    guard !scanInFlight else { return }
    scanInFlight = true
    let scanGeneration = generation
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let result = Self.hasSelectionOverlay()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.generation == scanGeneration, self.timer != nil else { return }
        self.scanInFlight = false
        guard let result else { return }
        if self.overlay != result {
          self.overlay = result
          self.refresh()
        }
      }
    }
  }

  private static func hasSelectionOverlay() -> Bool? {
    guard
      let infos = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]]
    else { return nil }
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return nil }
    let displays = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    let ownPID = getpid()
    for info in infos {
      guard let layer = info[kCGWindowLayer as String] as? Int,
        layer > 0,
        let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
        let dictionary = info[kCGWindowBounds as String] as? [String: Any],
        let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary)
      else { continue }
      guard
        layer >= Int(CGWindowLevelForKey(.popUpMenuWindow))
          || bounds.width > 250 && bounds.height > 30
      else { continue }
      let metadata = CaptureWindowMetadata(
        bounds: bounds, layer: layer, ownerPID: pid,
        ownerBundle: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
      if isCaptureOverlay(metadata, displays: displays, ownPID: ownPID) { return true }
    }
    return false
  }

  private func hasScreenCaptureProcess() -> Bool? {
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]
    var length = 0
    guard sysctl(&query, u_int(query.count), nil, &length, nil, 0) == 0 else { return nil }
    let capacity = (length / MemoryLayout<kinfo_proc>.stride) + 32
    var processes = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
    var bytes = processes.count * MemoryLayout<kinfo_proc>.stride
    let result = processes.withUnsafeMutableBytes { buffer in
      sysctl(&query, u_int(query.count), buffer.baseAddress, &bytes, nil, 0)
    }
    guard result == 0 else { return nil }
    let count = min(processes.count, bytes / MemoryLayout<kinfo_proc>.stride)
    for index in 0..<count {
      if withUnsafeBytes(
        of: &processes[index].kp_proc.p_comm, { $0.starts(with: "screencapture\0".utf8) })
      {
        return true
      }
    }
    return false
  }
}
