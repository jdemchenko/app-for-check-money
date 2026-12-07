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
    @State private var isPreparingCrop = false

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
                isPreparingCrop = true
                Task {
                    let working = await Self.loadWorkingImage(from: item)
                    await MainActor.run {
                        pickerItem = nil
                        isPreparingCrop = false
                        if let working {
                            pendingCropImage = working
                            showCrop = true
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $showCrop) {
                Group {
                    if let pendingCropImage {
                        ProfileAvatarCropView(
                            workingImage: pendingCropImage,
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
            .overlay {
                if isPreparingCrop || profile.isSavingAvatar {
                    ZStack {
                        Color.black.opacity(0.18).ignoresSafeArea()
                        ProgressView()
                            .padding(18)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .allowsHitTesting(true)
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
                        .disabled(isPreparingCrop || profile.isSavingAvatar)

                        if profile.avatarThumbnail != nil {
                            Button(role: .destructive) {
                                profile.clearAvatar()
                            } label: {
                                Text(L10n.string("profile.photo.remove"))
                                    .font(.subheadline)
                            }
                            .buttonStyle(.plain)
                            .disabled(profile.isSavingAvatar)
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

    /// Load picker bytes off the main actor and downsample before showing the crop UI.
    private static func loadWorkingImage(from item: PhotosPickerItem) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            if let down = ProfileImageProcessing.downsample(
                data: data,
                maxPixelSize: ProfileImageProcessing.cropWorkingMaxPixel
            ) {
                return ProfileImageProcessing.normalizedOrientation(down)
            }
            guard let raw = UIImage(data: data) else { return nil }
            return ProfileImageProcessing.downsample(
                image: raw,
                maxPixelSize: ProfileImageProcessing.cropWorkingMaxPixel
            )
        }.value
    }
}

/// Compact circular avatar used in Settings profile row.
struct ProfileAvatarView: View {
    var size: CGFloat = 44
    @ObservedObject private var profile = ProfileStore.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let image = profile.avatarThumbnail {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.medium)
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
