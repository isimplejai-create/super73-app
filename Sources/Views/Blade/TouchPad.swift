import SwiftUI
import UIKit

/// A clear area that follows one finger, in points of its own. SwiftUI's drag can end without saying so when a second
/// finger lands or the system steps in, and a level must never be sent from a drag that was taken away.
struct TouchPad: UIViewRepresentable {
    enum Touch { case down(Double), moved(Double), up, taken }
    let onTouch: (Touch) -> Void

    func makeUIView(context: Context) -> Pad { Pad() }

    func updateUIView(_ pad: Pad, context: Context) { pad.onTouch = onTouch }

    final class Pad: UIView {
        var onTouch: (Touch) -> Void = { _ in }
        private var finger: UITouch?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("made in code") }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if finger != nil {
                // A second finger: nobody slides a level with two.
                release(.taken)
                return
            }
            guard touches.count == 1, let touch = touches.first,
                  (event?.touches(for: self)?.count ?? 1) == 1 else { return }
            finger = touch
            onTouch(.down(touch.location(in: self).x))
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let finger, touches.contains(finger) else { return }
            onTouch(.moved(finger.location(in: self).x))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let finger, touches.contains(finger) else { return }
            release(.up)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let finger, touches.contains(finger) else { return }
            release(.taken)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil && finger != nil { release(.taken) }
        }

        private func release(_ how: Touch) {
            finger = nil
            onTouch(how)
        }
    }
}
