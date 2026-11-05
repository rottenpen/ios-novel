import SwiftUI
import UIKit
import ReaderCore

/// A native edge recognizer does not reserve a transparent strip over the text.
/// Vertical pans must fail its direction check before they can dismiss the reader.
struct ReaderEdgeExit: UIViewRepresentable {
    let enabled: Bool
    let onExit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onExit: onExit) }

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.onAttach = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(from: view)
        }
        context.coordinator.enabled = enabled
        return view
    }

    func updateUIView(_ uiView: AttachmentView, context: Context) {
        context.coordinator.onExit = onExit
        context.coordinator.enabled = enabled
        context.coordinator.recognizer.isEnabled = enabled
        context.coordinator.attach(from: uiView)
    }

    static func dismantleUIView(_ uiView: AttachmentView, coordinator: Coordinator) {
        uiView.onAttach = nil
        coordinator.detach()
    }

    final class AttachmentView: UIView {
        var onAttach: ((UIView) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { onAttach?(self) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = true
        var onExit: () -> Void
        weak var host: UIView?
        lazy var recognizer: UIScreenEdgePanGestureRecognizer = {
            let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle(_:)))
            gesture.edges = .left
            gesture.delegate = self
            gesture.cancelsTouchesInView = true
            return gesture
        }()

        init(onExit: @escaping () -> Void) { self.onExit = onExit }

        func attach(from view: UIView) {
            guard view.window != nil else { return }
            var responder: UIResponder? = view
            while let current = responder {
                if let controller = current as? UIViewController {
                    guard host !== controller.view else { return }
                    detach()
                    host = controller.view
                    controller.view.addGestureRecognizer(recognizer)
                    recognizer.isEnabled = enabled
                    return
                }
                responder = current.next
            }
        }

        func detach() {
            host?.removeGestureRecognizer(recognizer)
            host = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let gesture = gestureRecognizer as? UIScreenEdgePanGestureRecognizer else { return false }
            let velocity = gesture.velocity(in: host)
            return velocity.x > 0 && velocity.x > abs(velocity.y) * 1.5
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // 正文翻页已排除左边缘；同时识别避免 SwiftUI 的 pan 抢先阻断 edge pan。
            otherGestureRecognizer is UIPanGestureRecognizer
        }

        @objc private func handle(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard enabled, gesture.state == .ended else { return }
            let translation = gesture.translation(in: host)
            if PageTurnGesture.shouldExit(horizontal: translation.x, vertical: translation.y) {
                onExit()
            }
        }
    }
}
