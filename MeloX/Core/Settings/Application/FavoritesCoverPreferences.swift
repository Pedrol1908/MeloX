import Foundation
import Observation

enum FavoritesCoverStyle: String, CaseIterable {
    case playlist
    case collage
    case latest
    case photo

    var title: String {
        switch self {
        case .playlist: L10n.string("ui.favorites.cover.playlist")
        case .collage: L10n.string("ui.favorites.cover.collage")
        case .latest: L10n.string("ui.favorites.cover.latest")
        case .photo: L10n.string("ui.favorites.cover.photo")
        }
    }
}

@MainActor
@Observable
final class FavoritesCoverPreferences {
    private enum Key {
        static let style = "melox.favorites.coverStyle"
        static let photoID = "melox.favorites.coverPhotoID"
    }

    private let defaults: UserDefaults
    private(set) var photoURL: URL?
    var style: FavoritesCoverStyle {
        didSet { defaults.set(style.rawValue, forKey: Key.style) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = FavoritesCoverStyle(rawValue: defaults.string(forKey: Key.style) ?? "") ?? .playlist
        let url = defaults.string(forKey: Key.photoID).flatMap(UUID.init(uuidString:)).map(Self.fileURL)
        let savedPhoto = url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        photoURL = savedPhoto
        style = saved == .photo && savedPhoto == nil ? .playlist : saved
    }

    private nonisolated static func fileURL(_ id: UUID) -> URL {
        AppStorageLocations.applicationSupportRoot()
            .appending(path: "FavoritesCover", directoryHint: .isDirectory)
            .appending(path: "\(id.uuidString).jpg")
    }

    func setPhoto(_ data: Data) async throws {
        let id = UUID()
        let destination = Self.fileURL(id)
        // Keep a small, orientation-correct copy, without the original photo's metadata.
        try await Task.detached(priority: .userInitiated) {
            guard let jpeg = ArtworkThumbnailEncoder.jpegData(
                from: data, maximumPixelSize: 1_080, compressionQuality: 0.9, maximumByteCount: 800_000
            ) else { throw CocoaError(.fileReadCorruptFile) }
            var folder = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try jpeg.write(to: destination, options: .atomic)
        }.value
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: destination)
            throw CancellationError()
        }
        let previous = photoURL
        photoURL = destination
        defaults.set(id.uuidString, forKey: Key.photoID)
        style = .photo
        if let previous { try? FileManager.default.removeItem(at: previous) }
    }

    func removePhoto() throws {
        if let photoURL, FileManager.default.fileExists(atPath: photoURL.path) {
            try FileManager.default.removeItem(at: photoURL)
        }
        photoURL = nil
        defaults.removeObject(forKey: Key.photoID)
        if style == .photo { style = .playlist }
    }
}
