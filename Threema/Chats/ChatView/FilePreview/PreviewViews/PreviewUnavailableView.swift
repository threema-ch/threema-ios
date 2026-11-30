import SwiftUI
import ThreemaMacros

struct PreviewUnavailableView: View {
    let viewModel: PreviewUnavailableViewModel

    @State private var shareAnchor = PopoverAnchor()

    var body: some View {
        ContentUnavailableView {
            Label(viewModel.fileName ?? "", systemImage: viewModel.thumbnailSymbolName)
        } description: {
            Text(viewModel.fileSizeText ?? "")
        } actions: {
            if viewModel.isShareable {
                Button {
                    viewModel.shareFile(from: shareAnchor.view)
                } label: {
                    Label(viewModel.shareButtonName, systemImage: "square.and.arrow.up")
                        .popoverAnchor(shareAnchor)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}
