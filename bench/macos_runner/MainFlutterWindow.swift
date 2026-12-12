import Cocoa
import FlutterMacOS

/// The benchmark's window: as large as the web page it stands in for, and
/// parked so that only its corner shows. Hidden altogether it would get no
/// frames.
class MainFlutterWindow: NSWindow {
  private static let size = NSSize(width: 1280, height: 800)
  private static let visibleCorner: CGFloat = 6

  override func awakeFromNib() {
    let controller = FlutterViewController()
    styleMask = [.borderless]
    contentViewController = controller
    let screen = (NSScreen.main ?? NSScreen.screens[0]).frame
    let origin = NSPoint(
      x: screen.maxX - Self.visibleCorner,
      y: screen.minY - Self.size.height + Self.visibleCorner)
    setFrame(NSRect(origin: origin, size: Self.size), display: true)
    level = .floating
    ignoresMouseEvents = true
    hasShadow = false
    RegisterGeneratedPlugins(registry: controller)
    super.awakeFromNib()
    orderFrontRegardless()
  }

  // AppKit would move the window back onto the screen.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}
