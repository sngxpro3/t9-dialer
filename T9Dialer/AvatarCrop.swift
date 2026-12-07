import SwiftUI
import UIKit

// MARK: - Crop geometry (pure, unit-testable)

/// Geometry for the square avatar crop: how the picked photo is
/// scaled and positioned inside the crop square, and how the final
/// cropped image is rendered.
///
/// The preview and the render share the same geometry: the image is
/// drawn at `image.size * scale`, centred in a `cropSize × cropSize`
/// square and shifted by `offset`. `scale` starts at the aspect-fill
/// base scale (the smallest scale at which the image fully covers
/// the square) and can be pinched up to 4× that; `offset` is clamped
/// so the square is always fully covered — the user can never drag
/// the image so far that empty space shows inside the crop.
///
/// All helpers are pure functions, so they can be unit-tested
/// without a view or a photo library.
enum AvatarCropGeometry {
    /// Maximum zoom, as a multiple of the base scale.
    static let maxZoomFactor: CGFloat = 4

    /// Aspect-fill base scale: the smallest scale at which the image
    /// fully covers the crop square.
    static func baseScale(imageSize: CGSize, cropSize: CGFloat) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0, cropSize > 0 else { return 1 }
        return max(cropSize / imageSize.width, cropSize / imageSize.height)
    }

    /// Clamp a scale to [baseScale, baseScale * 4].
    static func clampedScale(_ scale: CGFloat, baseScale: CGFloat) -> CGFloat {
        min(max(scale, baseScale), baseScale * maxZoomFactor)
    }

    /// The largest offset (in points, per axis) that still keeps the
    /// crop square fully covered by the image at `scale`.
    static func maxOffset(imageSize: CGSize, scale: CGFloat, cropSize: CGFloat) -> CGSize {
        CGSize(
            width: max(0, (imageSize.width * scale - cropSize) / 2),
            height: max(0, (imageSize.height * scale - cropSize) / 2)
        )
    }

    /// Clamp an offset so the crop square is always fully covered.
    static func clampedOffset(_ offset: CGSize, imageSize: CGSize, scale: CGFloat, cropSize: CGFloat) -> CGSize {
        let maxOff = maxOffset(imageSize: imageSize, scale: scale, cropSize: cropSize)
        return CGSize(
            width: min(max(offset.width, -maxOff.width), maxOff.width),
            height: min(max(offset.height, -maxOff.height), maxOff.height)
        )
    }

    /// The rect to draw the image in, inside a `cropSize × cropSize`
    /// canvas, so the rendered crop matches the preview: image
    /// centred, scaled by `scale`, shifted by `offset`.
    static func drawRect(imageSize: CGSize, scale: CGFloat, offset: CGSize, cropSize: CGFloat) -> CGRect {
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: (cropSize - width) / 2 + offset.width,
            y: (cropSize - height) / 2 + offset.height,
            width: width,
            height: height
        )
    }

    /// Render the cropped square from the image, using the same
    /// geometry as the preview. `draw(in:)` honours the image's
    /// orientation, so a sideways photo crops the way it was
    /// previewed. Returns nil for an empty image.
    static func renderedCrop(from image: UIImage, scale: CGFloat, offset: CGSize, cropSize: CGFloat) -> UIImage? {
        guard image.size.width > 0, image.size.height > 0, cropSize > 0 else { return nil }
        let rect = drawRect(imageSize: image.size, scale: scale, offset: offset, cropSize: cropSize)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: cropSize, height: cropSize))
        return renderer.image { _ in image.draw(in: rect) }
    }
}

// MARK: - Sheet target

/// The photo picked from the album, waiting to be cropped.
/// Identifiable so `ContactAvatarView` can present the crop sheet
/// with `.sheet(item:)`.
struct AvatarCropTarget: Identifiable {
    let id = UUID()
    let image: UIImage
}

// MARK: - Crop view

/// Crop sheet shown right after the user picks a photo from the
/// album, instead of saving the whole photo as the avatar.
///
/// The photo is shown inside a circular preview (the avatar is
/// always displayed as a circle): drag to move it, pinch to zoom
/// in/out. The crop square is always fully covered — the offset is
/// clamped, and zoom is limited to 4× the aspect-fill base scale.
/// "完成" renders the crop and saves it through `AvatarStore`
/// (downscaled to ≤512 px JPEG, as before); "取消" discards the
/// pick. The parent reloads the avatar from the `.avatarDidChange`
/// notification that saving posts.
///
/// Photo album only — there is deliberately no WeChat avatar option
/// (see `AvatarStore`).
struct AvatarCropView: View {
    /// Side of the crop square, in points. 300 pt fits every iPhone
    /// this app targets (minimum width 375 pt) with padding to spare.
    static let cropSize: CGFloat = 300

    let image: UIImage
    let contactID: String
    /// Called when the sheet should close, whether the user finished
    /// or cancelled; the parent clears the sheet item.
    let onDone: () -> Void

    @State private var scale: CGFloat
    @State private var lastScale: CGFloat
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private var baseScale: CGFloat {
        AvatarCropGeometry.baseScale(imageSize: image.size, cropSize: Self.cropSize)
    }

    init(image: UIImage, contactID: String, onDone: @escaping () -> Void) {
        self.image = image
        self.contactID = contactID
        self.onDone = onDone
        let base = AvatarCropGeometry.baseScale(imageSize: image.size, cropSize: Self.cropSize)
        _scale = State(initialValue: base)
        _lastScale = State(initialValue: base)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ZStack {
                    Color(.systemGray6)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: image.size.width * scale, height: image.size.height * scale)
                        .offset(offset)
                }
                .frame(width: Self.cropSize, height: Self.cropSize)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white, lineWidth: 2).shadow(radius: 2))
                .gesture(dragGesture.simultaneously(with: pinchGesture))
                .padding(.top, 24)

                Text("拖动移动图片，双指缩放")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text("圆形内就是头像最终的样子；完成后只保存裁剪出的部分。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Spacer()
            }
            .navigationTitle("裁剪头像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDone() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { saveCrop() }
                }
            }
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = AvatarCropGeometry.clampedOffset(
                    CGSize(width: lastOffset.width + value.translation.width,
                           height: lastOffset.height + value.translation.height),
                    imageSize: image.size, scale: scale, cropSize: Self.cropSize)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private var pinchGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let newScale = AvatarCropGeometry.clampedScale(lastScale * value, baseScale: baseScale)
                scale = newScale
                offset = AvatarCropGeometry.clampedOffset(
                    offset, imageSize: image.size, scale: newScale, cropSize: Self.cropSize)
            }
            .onEnded { _ in
                lastScale = scale
                lastOffset = offset
            }
    }

    /// Render the crop the user framed, downscale it to ≤512 px
    /// JPEG via `AvatarStore`, and save it for this contact.
    private func saveCrop() {
        guard let cropped = AvatarCropGeometry.renderedCrop(
            from: image, scale: scale, offset: offset, cropSize: Self.cropSize),
              let jpeg = AvatarStore.downscaledJPEGData(from: cropped) else { return }
        AvatarStore.saveJPEGData(jpeg, for: contactID)
        onDone()
    }
}
