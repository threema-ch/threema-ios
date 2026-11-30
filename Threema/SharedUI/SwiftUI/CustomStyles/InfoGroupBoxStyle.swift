import Foundation
import SwiftUI

struct InfoGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading) {
            configuration.label
                .font(.headline)
            configuration.content
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.gray.opacity(0.2))
        )
    }

    private var cornerRadius: CGFloat {
        if #available(iOS 26.0, *) {
            26
        }
        else {
            8
        }
    }
}

extension GroupBoxStyle where Self == InfoGroupBoxStyle {
    static var info: Self {
        .init()
    }
}
