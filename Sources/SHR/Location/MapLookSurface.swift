import SwiftUI

// SwiftUI's drag tracking can bypass the local key monitor until mouse-up.
// Handle each mouse event separately so AppKit keeps dispatching both inputs.
struct MapLookSurface: NSViewRepresentable {
    let session: LocationSession
    let focus: () -> Void

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.input = self
    }

    final class Surface: NSView {
        var input: MapLookSurface?
        private var previous: NSPoint?

        override func mouseDown(with event: NSEvent) {
            input?.focus()
            previous = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let previous, let session = input?.session else { return }
            self.previous = point
            let sensitivity: Float = 0.005
            session.look(
                horizontal: Float(point.x - previous.x) * sensitivity,
                vertical: Float(point.y - previous.y) * sensitivity)
        }

        override func mouseUp(with event: NSEvent) {
            previous = nil
            input?.session.endLook()
        }
    }
}
