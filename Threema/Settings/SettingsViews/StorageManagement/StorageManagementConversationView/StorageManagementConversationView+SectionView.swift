import SwiftUI
import ThreemaMacros

extension StorageManagementConversationView {
    
    // MARK: - SectionView
    
    struct SectionView: View {
        
        @Binding var amount: Int
        let section: Section
        var headerTapAction: (() -> Void)?
        /// Called with the button, for popovers to point at
        let action: (UIView?) -> Void

        var body: some View {
            StorageView(bodyText: section.localizedDescription) {
                ConversationManageButton(action: action)
                    .disabled(amount == 0)
            } header: {
                LabelHeader(
                    symbol: section.symbol,
                    title: section.localizedTitle,
                    secondary: "\(amount)"
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    headerTapAction?()
                }
                .allowsHitTesting(headerTapAction != nil)
            }
        }
    }
    
    // MARK: - SectionView Components
    
    struct StorageView<Content: View, Header: View>: View {
        var bodyText: String
        var content: () -> Content
        var header: () -> Header
        
        var body: some View {
            GroupBox(
                label: header(),
                content: {
                    Text(bodyText)
                        .padding(.top, 1)
                        .padding(.bottom, 8)
                        .font(.footnote)
                    Spacer()
                    content()
                }
            )
            .groupBoxStyle(.storageManagement)
        }
    }
    
    struct ConversationManageButton: View {
        let action: (UIView?) -> Void

        @State private var anchor = PopoverAnchor()

        var body: some View {
            Button {
                action(anchor.view)
            } label: {
                Text(#localize("manage"))
                    .font(.headline)
                    .padding(4)
                    .frame(maxWidth: .infinity)
                    .popoverAnchor(anchor)
            }
        }
    }

    struct LabelHeader: View {
        let symbol: String
        let title: String
        let secondary: String
        
        var body: some View {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text(secondary)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
