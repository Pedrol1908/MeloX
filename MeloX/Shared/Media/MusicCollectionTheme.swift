import SwiftUI

extension ArtworkDetailPalette {
    var colorScheme: ColorScheme {
        prefersDarkAppearance ? .dark : .light
    }

    /// Keep album hue while reserving enough contrast for the white title and controls.
    var collectionColor: Color {
        let peak = max(backgroundRGB.x, backgroundRGB.y, backgroundRGB.z)
        let scale = min(1.65, 0.49 / max(peak, 0.01))
        let rgb = backgroundRGB * scale
        return Color(red: max(0.12, rgb.x), green: max(0.12, rgb.y), blue: max(0.12, rgb.z))
    }

    var backgroundColor: Color {
        Color(
            red: backgroundRGB.x,
            green: backgroundRGB.y,
            blue: backgroundRGB.z
        )
    }
}

func filterMusicCollectionTracks(_ tracks: [Song], query: String) -> [Song] {
    let keywords = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !keywords.isEmpty else { return tracks }
    return tracks.filter { musicCollectionTrackMatches($0, keywords: keywords) }
}

func musicCollectionTrackMatches(_ song: Song, keywords: String) -> Bool {
    song.name.localizedCaseInsensitiveContains(keywords)
        || song.artistText.localizedCaseInsensitiveContains(keywords)
        || (song.album?.name.localizedCaseInsensitiveContains(keywords) ?? false)
}
