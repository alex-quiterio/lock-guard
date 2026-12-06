// The menu bar icon: the app's Jolly Roger as an 18 pt flag. A solid flag with the skull cut out when the guard is on,
// an outline when it is off, and a red flag after an alert.
import AppKit

enum MenuIcon {
    enum State {
        case on, off, alert
    }

    static func image(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(state)
            return true
        }
        // A template follows the menu bar's colours; the alert keeps its red.
        image.isTemplate = state != .alert
        image.accessibilityDescription = "Lock Guard"
        return image
    }

    private static func draw(_ state: State) {
        let color: NSColor = state == .alert ? .systemRed : .black
        color.setFill()
        color.setStroke()
        NSBezierPath(roundedRect: NSRect(x: 1.8, y: 1.2, width: 1.6, height: 15.6), xRadius: 0.8, yRadius: 0.8).fill()

        let flag = NSBezierPath()
        flag.move(to: NSPoint(x: 3.4, y: 16.4))
        flag.curve(to: NSPoint(x: 16.6, y: 15.8), controlPoint1: NSPoint(x: 7.6, y: 18), controlPoint2: NSPoint(x: 12.2, y: 14.2))
        flag.curve(to: NSPoint(x: 16.2, y: 6.6), controlPoint1: NSPoint(x: 15.8, y: 12.6), controlPoint2: NSPoint(x: 16.8, y: 9.2))
        flag.curve(to: NSPoint(x: 3.4, y: 7.2), controlPoint1: NSPoint(x: 12.2, y: 5.2), controlPoint2: NSPoint(x: 7.6, y: 8.8))
        flag.close()
        if state == .off {
            flag.lineWidth = 1.2
            flag.stroke()
            return
        }

        flag.fill()
        // The skull is cut out of the flag; its eyes stay in the flag's colour.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .clear
        NSBezierPath(ovalIn: NSRect(x: 7.4, y: 10.3, width: 5.2, height: 4.8)).fill()
        NSBezierPath(roundedRect: NSRect(x: 8.5, y: 8.7, width: 3, height: 2.4), xRadius: 0.7, yRadius: 0.7).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSBezierPath(ovalIn: NSRect(x: 8.4, y: 11.6, width: 1.3, height: 1.5)).fill()
        NSBezierPath(ovalIn: NSRect(x: 10.3, y: 11.6, width: 1.3, height: 1.5)).fill()
    }
}
