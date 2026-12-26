<p align="center">
  <a href="https://raw.githubusercontent.com/eyedroot/HamsterCursor/main/media/hamster-cursor.mp4">
    <img src="media/preview.gif" width="864" alt="Hamster Cursor for macOS. A golden hamster runs after a sunflower seed and taps it with a paw.">
  </a>
</p>

<p align="center">
  <strong><a href="https://raw.githubusercontent.com/eyedroot/HamsterCursor/main/media/hamster-cursor.mp4">Download the 16-second demo (MP4)</a></strong>
  &nbsp; · &nbsp; 1080p at 60 fps &nbsp; · &nbsp; <a href="#quick-start">Quick start</a> &nbsp; · &nbsp; <a href="#menu-bar-controls">Controls</a>
</p>

**Hamster Cursor** is a macOS menu bar app that turns your pointer into a sunflower seed. A tiny 3D hamster chases it across the screen.

Aim with **the pointed tip of the seed**. When you click, the hamster reaches out with a paw without turning away. The seed rocks around the tip while macOS handles the click at the original mouse location.

## Quick start

Use a Mac with a Metal-capable GPU and Xcode or the Xcode Command Line Tools. Choose a local folder outside iCloud Drive for the build. The app uses Swift, AppKit, and Metal with no third-party packages.

```sh
git clone https://github.com/eyedroot/HamsterCursor.git
cd HamsterCursor
./HamsterCursor/build.sh
open ./HamsterCursor.app
```

Look for the **paw print in the menu bar**. The app starts without a Dock icon or a main window. The build script creates an ad hoc signed app in the repository root. You can move it to Applications after quitting it.

## A few things to try

- **Trace a circle.** The hamster changes direction and crosses behind the seed. Move straight up for a view of its striped back and tiny tail.
- **Flick sideways or scroll.** A quick flick sends the hamster into a tumble. Scrolling makes it spin.
- **Pause for five seconds.** Watch it close its eyes and breathe. Move the mouse to wake it up.

<p align="center">
  <img src="media/coats.png" width="864" alt="Three hamster coats, from left to right, Golden, Cocoa, and Snow.">
</p>

## Menu bar controls

The menu is in Korean. Your coat and size choices persist between launches.

| Menu item | Action |
| --- | --- |
| 골든 · 코코아 · 스노우 | Choose Golden, Cocoa, or Snow |
| 작게 · 보통 · 크게 | Set the size to 44, 62, or 86 pt |
| 햄스터 커서 일시 정지 · 햄스터 커서 다시 시작 | Pause or resume the hamster |
| 캡처용으로 10초 숨기기 | Hide for ten seconds, then resume automatically |
| 캡처용 숨김 취소 | End a timed hide early |
| 햄스터 커서 종료 | Quit and restore the system pointer |

## Screenshots and compatibility

The hamster sits in a transparent window that lets mouse events pass through. The window stays clear of the click point so a window picker can select the app underneath.

Hamster Cursor hides during macOS screenshot sessions, while Shottr is active, and when it detects a full-display selection overlay. Detection is best effort. Some instant captures can include the hamster, and other full-screen overlays can trigger a pause. Use **캡처용으로 10초 숨기기** before taking a shot if needed.

Tested on Apple silicon with macOS 27.4 and Swift 6.4.4. The app uses private WindowServer APIs to hide the system pointer while another app is active. Behavior can change across macOS versions. If you see two pointers, pause or quit from the paw menu.

## Under the fur

The [Metal shader](HamsterCursor/Hamster.metal) draws the body, fur, whiskers, and paws from geometry and procedural shading. [Motion.swift](HamsterCursor/Motion.swift) turns mouse movement into a heading and stride. [Placement.swift](HamsterCursor/Placement.swift) keeps the hamster behind the seed and steers it away from screen edges.

The demo uses the app’s renderer with a scripted mouse path. The close-ups and three-coat comparison are enlarged for the demo.

<details>
<summary><strong>Build checks and preview generation</strong></summary>

Run these from the repository root after building. The checks exercise movement, paw timing, placement, capture detection, and antialiasing without taking over your pointer.

```sh
./HamsterCursor.app/Contents/MacOS/HamsterCursor --size-test
./HamsterCursor.app/Contents/MacOS/HamsterCursor --test
```

To render a local motion preview and a PNG of the three coats, pass an output path. The rendering checks require Metal.

```sh
mkdir -p .build
./HamsterCursor.app/Contents/MacOS/HamsterCursor --test .build/motion.gif
```

</details>
