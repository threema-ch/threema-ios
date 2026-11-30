import SwiftUI

/// The UIKit view behind a SwiftUI view, so UIKit popovers such as share sheets can point at it
///
/// Keep it in `@State` and attach it with `popoverAnchor(_:)`.
@MainActor
final class PopoverAnchor {
    fileprivate(set) weak var view: UIView?
}

extension View {
    /// Places the view of `anchor` behind this view
    func popoverAnchor(_ anchor: PopoverAnchor) -> some View {
        background(PopoverAnchorView(anchor: anchor))
    }
}

// MARK: - PopoverAnchorView

private struct PopoverAnchorView: UIViewRepresentable {
    let anchor: PopoverAnchor

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        anchor.view = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        anchor.view = uiView
    }
}
