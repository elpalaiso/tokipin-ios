import SwiftUI
import UIKit

/// Reports two-finger pinches on the view it backs, alongside scrolling and taps. The recognizer
/// sits on the window (so it runs alongside scrolling) but only takes touches inside this view:
/// in two panes a pinch starts only when both fingers are in the calendar pane, and one finger per
/// pane stays two one-finger gestures (UX v0.4 §4).
/// SwiftUI's MagnifyGesture loses to ScrollView and card gestures, so this uses a
/// UIKit recognizer that runs alongside scrolling.
struct PinchCatcher: UIViewRepresentable {
    var isEnabled: Bool
    /// Midpoint between the fingers, in window coordinates.
    var onBegin: (CGPoint) -> Void
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void
    /// Ctrl + mouse wheel (UX v0.4 §6.3): +1 = wheel away (more detail), -1 = towards; once per
    /// wheel gesture, at the pointer (window coordinates).
    var onWheel: ((Int, CGPoint) -> Void)? = nil

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.recognizer.isEnabled = isEnabled
        context.coordinator.wheel.isEnabled = isEnabled && onWheel != nil
    }

    static func dismantleUIView(_ view: HostView, coordinator: Coordinator) {
        coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
        coordinator.wheel.view?.removeGestureRecognizer(coordinator.wheel)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let coordinator else { return }
            coordinator.area = self
            coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
            coordinator.wheel.view?.removeGestureRecognizer(coordinator.wheel)
            window?.addGestureRecognizer(coordinator.recognizer)
            window?.addGestureRecognizer(coordinator.wheel)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PinchCatcher
        let recognizer = UIPinchGestureRecognizer()
        /// Scroll-only pan (no touches) for Ctrl + wheel.
        let wheel = UIPanGestureRecognizer()
        private var lastWheel: TimeInterval = 0
        /// The view whose bounds are the pinch area.
        weak var area: UIView?

        init(parent: PinchCatcher) {
            self.parent = parent
            super.init()
            recognizer.addTarget(self, action: #selector(handle(_:)))
            // Once two fingers pinch, cancel the touch so a date or card under a finger isn't tapped.
            recognizer.cancelsTouchesInView = true
            recognizer.delaysTouchesBegan = false
            recognizer.delegate = self
            wheel.allowedScrollTypesMask = .all
            wheel.allowedTouchTypes = []
            wheel.cancelsTouchesInView = false
            wheel.addTarget(self, action: #selector(handleWheel(_:)))
            wheel.delegate = self
        }

        @objc func handleWheel(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended || pan.state == .changed, let view = pan.view, let area,
                  PinchCatcher.accepts(pan.location(in: area), in: area.bounds) else { return }
            let dy = pan.translation(in: view).y
            guard abs(dy) > 0.5 else { return }
            let now = ProcessInfo.processInfo.systemUptime
            defer { lastWheel = now }
            // Notches closer than this belong to one gesture: one level per gesture.
            guard now - lastWheel > PinchCatcher.wheelGap else { return }
            // Content follows the wheel: wheel away scrolls content down (positive translation).
            parent.onWheel?(dy > 0 ? 1 : -1, pan.location(in: view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            if gestureRecognizer === wheel { return event.modifierFlags.contains(.control) }
            return true
        }

        @objc func handle(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                parent.onBegin(recognizer.location(in: recognizer.view))
            case .changed:
                parent.onChange(recognizer.scale)
            case .ended:
                parent.onEnd(recognizer.scale)
            case .cancelled, .failed:
                parent.onEnd(1)
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let area else { return false }
            return PinchCatcher.accepts(touch.location(in: area), in: area.bounds)
        }
    }

    static let wheelGap: TimeInterval = 0.35

    /// Whether a touch at `point` (in the pinch area's coordinates) belongs to this pinch area.
    static func accepts(_ point: CGPoint, in bounds: CGRect) -> Bool {
        bounds.contains(point)
    }
}
