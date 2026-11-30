import UIKit

extension UIPopoverPresentationController {
    /// Anchors the popover to `sourceView`, or in the center of `fallbackView` without an arrow if `sourceView` is not
    /// on screen
    func anchor(to sourceView: UIView?, orCenterOf fallbackView: UIView) {
        guard let sourceView, sourceView.window != nil else {
            anchorInCenter(of: fallbackView)
            return
        }
        self.sourceView = sourceView
        sourceRect = sourceView.bounds
    }

    /// Anchors the popover in the center of `view` without an arrow, for presentations that have no source element
    func anchorInCenter(of view: UIView) {
        sourceView = view
        sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        permittedArrowDirections = []
    }
}
