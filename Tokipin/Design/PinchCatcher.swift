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

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.recognizer.isEnabled = isEnabled
    }

    static func dismantleUIView(_ view: HostView, coordinator: Coordinator) {
        coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let coordinator else { return }
            coordinator.area = self
            coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
            window?.addGestureRecognizer(coordinator.recognizer)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PinchCatcher
        let recognizer = UIPinchGestureRecognizer()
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

    /// Whether a touch at `point` (in the pinch area's coordinates) belongs to this pinch area.
    static func accepts(_ point: CGPoint, in bounds: CGRect) -> Bool {
        bounds.contains(point)
    }
}
