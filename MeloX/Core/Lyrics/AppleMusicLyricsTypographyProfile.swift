import Foundation

/// Shared iPhone preset for the SwiftUI and Melisma lyric renderers.
nonisolated struct AppleMusicLyricsTypographyProfile: Equatable, Sendable {
    let primaryFontSize: Double

    static let iOS26_6 = Self(
        primaryFontSize: 29
    )
}
