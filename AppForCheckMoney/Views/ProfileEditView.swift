import SwiftUI
import PhotosUI

/// Edit local profile name and circular avatar (PhotosPicker → crop).
struct ProfileEditView: View {
    @ObservedObject private var profile = ProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draftName: String = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var pendingCropImage: UIImage?
    @State private var showCrop = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    avatarBlock
                    nameBlock
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("profile.edit.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        profile.displayName = draftName
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                draftName = profile.displayName
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await MainActor.run {
                            pendingCropImage = image
                            showCrop = true
                        }
                    }
                    await MainActor.run { pickerItem = nil }
                }
            }
            .fullScreenCover(isPresented: $showCrop) {
                Group {
                    if let pendingCropImage {
                        ProfileAvatarCropView(
                            source: pendingCropImage,
                            onCancel: {
                                showCrop = false
                                self.pendingCropImage = nil
                            },
                            onChoose: { cropped in
                                profile.setAvatar(cropped)
                                showCrop = false
                                self.pendingCropImage = nil
                            }
                        )
                    } else {
                        Color.black.ignoresSafeArea()
                            .onAppear { showCrop = false }
                    }
                }
            }
        }
    }

    private var avatarBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("profile.photo"))
            Text(L10n.string("profile.photoHint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                HStack(spacing: 16) {
                    ProfileAvatarView(size: 72)

                    VStack(alignment: .leading, spacing: 10) {
                        PhotosPicker(
                            selection: $pickerItem,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Text(L10n.string("profile.photo.choose"))
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: AppTheme.touchMin - 8)
                        }
                        .buttonStyle(.plain)

                        if profile.avatarImage != nil {
                            Button(role: .destructive) {
                                profile.clearAvatar()
                            } label: {
                                Text(L10n.string("profile.photo.remove"))
                                    .font(.subheadline)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var nameBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("profile.name"))
            Text(L10n.string("profile.nameHint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                TextField(L10n.string("profile.namePlaceholder"), text: $draftName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled(false)
                    .glassField()
            }
        }
    }
}

/// Compact circular avatar used in Settings profile row.
struct ProfileAvatarView: View {
    var size: CGFloat = 44
    @ObservedObject private var profile = ProfileStore.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let image = profile.avatarImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle()
                        .fill(scheme == .dark ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.white.opacity(0.94)))
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.38, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    ProfileEditView()
}
