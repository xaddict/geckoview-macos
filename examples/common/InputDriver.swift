import AppKit

/// Injects NSEvents through NSWindow.sendEvent (the path real events take) into a GeckoView.
/// Page coordinates have their origin at the top-left of Gecko's view.
final class InputDriver {
    let window: NSWindow
    let content: NSView
    init(window: NSWindow, content: NSView) {
        self.window = window
        self.content = content
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        content.convert(NSPoint(x: x, y: content.isFlipped ? y : content.bounds.height - y), to: nil)
    }

    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) {
        window.sendEvent(NSEvent.mouseEvent(
            with: type, location: point(x, y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: 1)!)
    }

    /// Hover handling in Gecko checks which window is under the real pointer, so move it too.
    func hover(_ x: CGFloat, _ y: CGFloat) {
        let screen = window.convertPoint(toScreen: point(x, y))
        CGWarpMouseCursorPosition(CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y))
        mouse(.mouseMoved, x, y)
    }

    func key(_ ch: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!)
        }
    }

    func step(_ delay: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: f)
    }
}
