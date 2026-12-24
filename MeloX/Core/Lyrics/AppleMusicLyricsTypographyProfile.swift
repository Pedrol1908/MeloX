import Foundation

/// The preset is shared by both iPhone lyric renderers. Keep the persisted
/// motion key separate so an existing custom style remains untouched.
nonisolated struct AppleMusicLyricsTypographyProfile: Equatable, Sendable {
    let primaryFontSize: Double
    let translationFontSize: Double

    static let iOS27_2 = Self(primaryFontSize: 34, translationFontSize: 20)
}
