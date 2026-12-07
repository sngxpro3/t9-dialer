import Foundation
import UIKit

/// Contact avatar images, saved locally by the user.
///
/// The user picks a photo from the album (SwiftUI PhotosPicker — no
/// full photo-library permission is needed for the picker itself).
/// There is deliberately NO WeChat avatar support: WeChat exposes no
/// API for a third-party app to pick a WeChat contact and use their
/// avatar, and iOS sandboxing forbids reading another app's data.
/// Photo album only — exactly the fallback Noah allowed.
///
/// Avatars live in Application Support/avatars/<sanitised id>.jpg and
/// never leave the device. They are keyed by the system contact
/// identifier; a contact with no usable identifier simply shows its
/// initial, as before.
enum AvatarStore {
    static let directoryName = "avatars"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(directoryName)
    }

    /// File-safe name for a contact identifier: CNContact identifiers
    /// can contain characters that are not safe in a file name, so
    /// anything outside [A-Za-z0-9_-] becomes "-".
    static func sanitizedFileName(for identifier: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = identifier.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let name = String(cleaned)
        return name.isEmpty ? "unknown" : name
    }

    static func fileURL(for identifier: String, in directory: URL? = nil) -> URL {
        (directory ?? defaultDirectory)
            .appendingPathComponent(sanitizedFileName(for: identifier) + ".jpg")
    }

    /// Save already-encoded JPEG data for a contact, then notify
    /// avatar views to reload. The `directory` parameter exists so
    /// tests can use a temporary directory; callers pass nil.
    static func saveJPEGData(_ data: Data, for identifier: String, in directory: URL? = nil) {
        let dir = directory ?? defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: identifier, in: dir), options: [.atomic])
        NotificationCenter.default.post(name: .avatarDidChange, object: identifier)
    }

    static func loadData(for identifier: String, in directory: URL? = nil) -> Data? {
        try? Data(contentsOf: fileURL(for: identifier, in: directory))
    }

    static func loadImage(for identifier: String, in directory: URL? = nil) -> UIImage? {
        guard let data = loadData(for: identifier, in: directory) else { return nil }
        return UIImage(data: data)
    }

    /// Remove a saved avatar (restores the initial). Posts the same
    /// reload notification as saving.
    static func deleteAvatar(for identifier: String, in directory: URL? = nil) {
        try? FileManager.default.removeItem(at: fileURL(for: identifier, in: directory))
        NotificationCenter.default.post(name: .avatarDidChange, object: identifier)
    }

    /// Downscale to at most `maxDimension` px on the long side and
    /// encode as JPEG, so stored avatars stay small.
    static func downscaledJPEGData(from image: UIImage, maxDimension: CGFloat = 512, quality: CGFloat = 0.85) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: quality)
    }
}

extension Notification.Name {
    /// Posted (object = contact identifier) whenever an avatar is
    /// saved or removed, so avatar views reload the image.
    static let avatarDidChange = Notification.Name("T9DialerAvatarDidChange")
}
