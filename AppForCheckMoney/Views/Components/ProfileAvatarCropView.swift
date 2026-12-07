import SwiftUI
import UIKit

/// Circular crop step after PhotosPicker — pinch to zoom, drag to reposition, Cancel / Choose.
/// Image always covers the circle (Apple Photos–style clamp). Works on a downsampled bitmap.
struct ProfileAvatarCropView: View {
    /// Orientation-normalized, downsampled working image.
    let workingImage: UIImage
    var onCancel: () -> Void
    var onChoose: (UIImage) -> Void

    @State private var userScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var pinchStartScale: CGFloat = 1
    @State private var dragStartOffset: CGSize = .zero
    @State private var isPinching = false
    @State private var isDragging = false
    @State private var isExporting = false
    @State private var cropDiameter: CGFloat = 280

    private let minScale: CGFloat = 1
    private let maxScale: CGFloat = 4

    private var imageSize: CGSize { workingImage.size }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let diameter = min(280, side - 48)
                let cover = ProfileImageProcessing.coverSize(imageSize: imageSize, crop: diameter)

                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: workingImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: cover.width * userScale, height: cover.height * userScale)
                        .offset(offset)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                        .gesture(
                            SimultaneousGesture(
                                dragGesture(cover: cover, crop: diameter),
                                pinchGesture(cover: cover, crop: diameter)
                            )
                        )

                    Rectangle()
                        .fill(Color.black.opacity(0.52))
                        .mask {
                            ZStack {
                                Rectangle().fill(Color.white)
                                Circle()
                                    .frame(width: diameter, height: diameter)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                        }
                        .allowsHitTesting(false)

                    Circle()
                        .strokeBorder(Color.white.opacity(0.95), lineWidth: 1.5)
                        .frame(width: diameter, height: diameter)
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .onAppear {
                    cropDiameter = diameter
                    offset = ProfileImageProcessing.clampOffset(
                        offset,
                        userScale: userScale,
                        coverSize: cover,
                        crop: diameter
                    )
                }
                .onChange(of: diameter) { _, newValue in
                    cropDiameter = newValue
                    let coverNow = ProfileImageProcessing.coverSize(imageSize: imageSize, crop: newValue)
                    offset = ProfileImageProcessing.clampOffset(
                        offset,
                        userScale: userScale,
                        coverSize: coverNow,
                        crop: newValue
                    )
                }
            }
            .navigationTitle(L10n.string("profile.crop.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { onCancel() }
                        .disabled(isExporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isExporting {
                        ProgressView()
                    } else {
                        Button(L10n.string("profile.crop.choose")) {
                            exportCropped()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private func dragGesture(cover: CGSize, crop: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = offset
                }
                let proposed = CGSize(
                    width: dragStartOffset.width + value.translation.width,
                    height: dragStartOffset.height + value.translation.height
                )
                offset = ProfileImageProcessing.clampOffset(
                    proposed,
                    userScale: userScale,
                    coverSize: cover,
                    crop: crop
                )
            }
            .onEnded { _ in
                isDragging = false
                dragStartOffset = offset
            }
    }

    private func pinchGesture(cover: CGSize, crop: CGFloat) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if !isPinching {
                    isPinching = true
                    pinchStartScale = userScale
                }
                let next = min(maxScale, max(minScale, pinchStartScale * value))
                userScale = next
                offset = ProfileImageProcessing.clampOffset(
                    offset,
                    userScale: next,
                    coverSize: cover,
                    crop: crop
                )
            }
            .onEnded { _ in
                isPinching = false
                withAnimation(AppTheme.springSoft) {
                    userScale = min(maxScale, max(minScale, userScale))
                    offset = ProfileImageProcessing.clampOffset(
                        offset,
                        userScale: userScale,
                        coverSize: cover,
                        crop: crop
                    )
                }
                pinchStartScale = userScale
                dragStartOffset = offset
            }
    }

    private func exportCropped() {
        isExporting = true
        let capturedScale = userScale
        let capturedOffset = offset
        let capturedCrop = cropDiameter
        let image = workingImage
        let outputEdge = ProfileStore.avatarPixelSize
        Task.detached(priority: .userInitiated) {
            let cropped = Self.renderCropped(
                image: image,
                userScale: capturedScale,
                offset: capturedOffset,
                cropDiameter: capturedCrop,
                outputEdge: outputEdge
            )
            await MainActor.run {
                isExporting = false
                if let cropped {
                    onChoose(cropped)
                } else {
                    onCancel()
                }
            }
        }
    }

    /// Maps the on-screen transform into a circular `outputEdge` bitmap.
    nonisolated private static func renderCropped(
        image: UIImage,
        userScale: CGFloat,
        offset: CGSize,
        cropDiameter: CGFloat,
        outputEdge: CGFloat
    ) -> UIImage? {
        let normalized = ProfileImageProcessing.normalizedOrientation(image)
        let imageSize = normalized.size
        guard imageSize.width > 0, imageSize.height > 0, cropDiameter > 0 else { return nil }

        let cover = ProfileImageProcessing.coverSize(imageSize: imageSize, crop: cropDiameter)
        let displayW = cover.width * userScale
        let displayH = cover.height * userScale
        let factor = outputEdge / cropDiameter

        let drawSize = CGSize(width: displayW * factor, height: displayH * factor)
        let drawOrigin = CGPoint(
            x: (outputEdge - drawSize.width) / 2 + offset.width * factor,
            y: (outputEdge - drawSize.height) / 2 + offset.height * factor
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: outputEdge, height: outputEdge),
            format: format
        )
        return renderer.image { _ in
            let rect = CGRect(x: 0, y: 0, width: outputEdge, height: outputEdge)
            UIBezierPath(ovalIn: rect).addClip()
            normalized.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
    }
}
