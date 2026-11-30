import SwiftUI
import ThreemaFramework
import ThreemaMacros

struct RevokeView: View {
    private let identity = MyIdentityStore.shared().identity!
    
    @Binding var tabSelection: Int
    @Binding var successViewType: SuccessViewType
    
    @State private var isDeleting = false
    @State private var textIsSameAsID = false
    @State private var enteredText = ""
    
    // Workaround: TextField has the wrong color
    @State private var textFieldColor: Color = .primary
    
    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack {
                    Text(#localize("my_profile_revoke_identity_view_title"))
                        .bold()
                        .font(.title2)
                    
                    GroupBox {
                        VStack(alignment: .leading) {
                            BulletText(string: String.localizedStringWithFormat(
                                #localize("my_profile_delete_bullet_id"),
                                TargetManager.localizedAppName
                            ))
                            BulletText(string: String.localizedStringWithFormat(
                                #localize("my_profile_delete_bullet_safe"),
                                TargetManager.localizedAppName
                            ))
                            BulletText(string: #localize("my_profile_delete_bullet_linked"))
                        }
                        .padding(.leading, 24.0)
                        .padding(.top, 1)
                        
                        VStack(alignment: .leading) {
                            Text(
                                String
                                    .localizedStringWithFormat(
                                        #localize("my_profile_revoke_identity_view_enter_id"),
                                        TargetManager.localizedAppName,
                                        identity
                                    )
                            )
                            
                            TextField(
                                String
                                    .localizedStringWithFormat(
                                        #localize("my_profile_revoke_identity_view_placeholder"),
                                        TargetManager.localizedAppName
                                    ),
                                text: $enteredText
                            )
                            .foregroundStyle(textFieldColor)
                            .apply {
                                if #available(iOS 26.0, *) {
                                    $0
                                        .textFieldStyle(.plain)
                                        .padding(.horizontal)
                                        .padding(.vertical, 12)
                                        .background(Color(.systemBackground), in: Capsule())
                                }
                                else {
                                    $0.textFieldStyle(.roundedBorder)
                                }
                            }
                            .textCase(.uppercase)
                            .textInputAutocapitalization(.characters)
                            .onChange(of: enteredText) {
                                // Workaround: TextField has the wrong color
                                textFieldColor = .primary
                                textIsSameAsID = enteredText == identity
                            }
                        }
                        .padding(.top)
                    } label: {
                        Label(
                            String.localizedStringWithFormat(
                                #localize("my_profile_revoke_info_delete"),
                                TargetManager.appName,
                                TargetManager.appName
                            ),
                            systemImage: "trash.circle.fill"
                        )
                    }
                    .groupBoxStyle(.info)
                    
                    GroupBox {
                        Label {
                            Text(String.localizedStringWithFormat(
                                #localize("my_profile_delete_info_revoke"),
                                TargetManager.localizedAppName
                            ))
                            .foregroundColor(textIsSameAsID ? .red : .primary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(
                                    .white,
                                    textIsSameAsID ? .red : .orange
                                )
                        }
                    } label: {
                        EmptyView()
                    }
                    .groupBoxStyle(.info)
                    
                    Spacer()
                    
                    VStack(spacing: 12) {
                        ThreemaButton(
                            title: #localize("my_profile_revoke_identity_view_button_revoke"),
                            role: .destructive,
                            style: .bordered,
                            size: .fullWidth
                        ) {
                            revokePressed()
                        }
                        .disabled(isDeleting)
                        .disabled(!textIsSameAsID)
                        
                        ThreemaButton(
                            title: #localize("back"),
                            style: .borderedProminent,
                            size: .fullWidth,
                            action: {
                                tabSelection = 0
                            }
                        )
                        .disabled(isDeleting)
                    }
                    .padding(.horizontal)
                }
                .frame(maxHeight: .infinity)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .opacity(tabSelection != 2 || successViewType == .revoke ? 1.0 : 0.0)
        .onTapGesture {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        }
    }
    
    private func revokePressed() {
        isDeleting = true
        Task { @MainActor in
            do {
                try await DeleteRevokeIdentityManager.revokeIdentity()
                DeleteRevokeIdentityManager.deleteBackups()
                await DeleteRevokeIdentityManager.deleteLocalData()
                successViewType = .revoke
                tabSelection = 2
            }
            catch {
                NotificationPresenterWrapper.shared.present(type: .revocationFailed)
                isDeleting = false
                enteredText = ""
            }
        }
    }
}

#Preview {
    RevokeView(tabSelection: .constant(1), successViewType: .constant(.revoke))
        .preferredColorScheme(.dark)
}
