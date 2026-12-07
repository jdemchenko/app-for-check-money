import SwiftUI
import UIKit

/// Circular crop step after PhotosPicker — pinch to zoom, drag to reposition, Cancel / Choose.
struct ProfileAvatarCropView: View {
    let source: UIImage
    var onCancel: () -> Void
    var onChoose: (UIImage) -> Void

    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    private let cropDiameter: CGFloat = 280

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let diameter = min(cropDiameter, side - 48)
                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: source)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(scale)
                        .offset(offset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .gesture(dragGesture)
                        .simultaneousGesture(magnificationGesture)

                    Circle()
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 2)
                        .frame(width: diameter, height: diameter)
                        .allowsHitTesting(false)

                    // Dim outside the crop circle.
                    Rectangle()
                        .fill(Color.black.opacity(0.45))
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
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .navigationTitle(L10n.string("profile.crop.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { onCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("profile.crop.choose")) {
                        if let cropped = renderCropped() {
                            onChoose(cropped)
                        } else {
                            onCancel()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(
                    width: baseOffset.width + value.translation.width,
                    height: baseOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                baseOffset = offset
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = max(1, min(4, baseScale * value))
            }
            .onEnded { _ in
                baseScale = scale
            }
    }

    /// Renders the circle-visible region into a square JPEG-ready bitmap.
    private func renderCropped() -> UIImage? {
        let outputSize = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: outputSize)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: outputSize))

            let fitted = fittedImageSize(in: outputSize)
            let drawSize = CGSize(
                width: fitted.width * scale,
                height: fitted.height * scale
            )
            // Map screen offset into output coordinates (cropDiameter ≈ output side).
            let scaleFactor = outputSize.width / cropDiameter
            let drawOrigin = CGPoint(
                x: (outputSize.width - drawSize.width) / 2 + offset.width * scaleFactor,
                y: (outputSize.height - drawSize.height) / 2 + offset.height * scaleFactor
            )
            source.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }

        // Clip to circle for a clean avatar asset.
        let circleRenderer = UIGraphicsImageRenderer(size: outputSize)
        return circleRenderer.image { _ in
            let rect = CGRect(origin: .zero, size: outputSize)
            UIBezierPath(ovalIn: rect).addClip()
            image.draw(in: rect)
        }
    }

    private func fittedImageSize(in bounds: CGSize) -> CGSize {
        let imageSize = source.size
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }
}
