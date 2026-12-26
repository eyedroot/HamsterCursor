import AppKit
import Darwin
import QuartzCore

final class CursorControl {
  private typealias MainConnection = @convention(c) () -> Int32
  private typealias SetConnectionProperty =
    @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
  private typealias CursorIsVisible = @convention(c) () -> Bool

  private let connection: MainConnection?
  private let setProperty: SetConnectionProperty?
  private let visibility: CursorIsVisible?
  private var ownsHide = false
  private var lastCheck = 0.0

  init() {
    let handle = UnsafeMutableRawPointer(bitPattern: -2)
    if let symbol = dlsym(handle, "CGSMainConnectionID") {
      connection = unsafeBitCast(symbol, to: MainConnection.self)
    } else {
      connection = nil
    }
    if let symbol = dlsym(handle, "CGSSetConnectionProperty") {
      setProperty = unsafeBitCast(symbol, to: SetConnectionProperty.self)
    } else {
      setProperty = nil
    }
    if let symbol = dlsym(handle, "CGCursorIsVisible") {
      visibility = unsafeBitCast(symbol, to: CursorIsVisible.self)
    } else {
      visibility = nil
    }
  }

  var visible: Bool? { visibility?() }

  func hide() {
    guard !ownsHide else { return }
    backgroundControl(true)
    ownsHide = CGDisplayHideCursor(CGMainDisplayID()) == .success
    if !ownsHide { backgroundControl(false) }
    lastCheck = CACurrentMediaTime()
  }

  func restore() {
    guard ownsHide else { return }
    backgroundControl(true)
    if CGDisplayShowCursor(CGMainDisplayID()) == .success {
      ownsHide = false
    }
  }

  func maintain() {
    guard ownsHide else { return }
    let now = CACurrentMediaTime()
    guard now - lastCheck >= 0.5 else { return }
    lastCheck = now
    guard visible == true else { return }
    // Balance the previous hide before reapplying it after an app or Space switch.
    guard CGDisplayShowCursor(CGMainDisplayID()) == .success else { return }
    ownsHide = false
    hide()
  }

  private func backgroundControl(_ enabled: Bool) {
    guard let connection, let setProperty else { return }
    let id = connection()
    _ = setProperty(
      id, id, "SetsCursorInBackground" as CFString,
      enabled ? kCFBooleanTrue : kCFBooleanFalse)
  }
}
