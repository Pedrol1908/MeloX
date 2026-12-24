import SwiftUI

struct NowPlayingArtworkTransitionModifier<ID: Hashable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    let isEnabled: Bool
    let isSource: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.matchedGeometryEffect(
                id: id,
                in: namespace,
                properties: .frame,
                isSource: isSource
            )
        } else {
            content
        }
    }
}

extension View {
    func nowPlayingArtworkTransition<ID: Hashable>(
        id: ID,
        in namespace: Namespace.ID,
        isEnabled: Bool,
        isSource: Bool = true
    ) -> some View {
        modifier(
            NowPlayingArtworkTransitionModifier(
                id: id,
                namespace: namespace,
                isEnabled: isEnabled,
                isSource: isSource
            )
        )
    }
}

struct NowPlayingSongHeader: View {
    static let referenceHeight: CGFloat = 72

    let song: Song
    let artworkNamespace: Namespace.ID
    let usesReferenceLayout: Bool
    let usesArtworkTransition: Bool
    let showsArtwork: Bool

    init(
        song: Song,
        artworkNamespace: Namespace.ID,
        usesReferenceLayout: Bool,
        usesArtworkTransition: Bool = true,
        showsArtwork: Bool = true
    ) {
        self.song = song
        self.artworkNamespace = artworkNamespace
        self.usesReferenceLayout = usesReferenceLayout
        self.usesArtworkTransition = usesArtworkTransition
        self.showsArtwork = showsArtwork
    }

    var body: some View {
        HStack(spacing: 12) {
            artwork
                .frame(width: artworkSize, height: artworkSize)

            NowPlayingTrackInfo(song: song, compact: true)
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if showsArtwork {
            ArtworkImage(
                url: song.album?.artworkURL,
                cornerRadius: usesReferenceLayout ? 12 : 10
            )
            .nowPlayingArtworkTransition(
                id: song.id,
                in: artworkNamespace,
                isEnabled: usesArtworkTransition,
                isSource: false
            )
        } else {
            Color.clear
        }
    }

    private var artworkSize: CGFloat {
        usesReferenceLayout ? Self.referenceHeight : 68
    }
}

/// Both headers reserve the same two action columns, even while the cover moves.
struct NowPlayingTrackInfo: View {
    let song: Song
    let compact: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: compact ? 0 : 1) {
                HStack(spacing: 6) {
                    FadingTrackText(text: song.markedTitle)
                        .font((compact ? Font.headline : .title3).weight(.heavy))
                    HeartModeNowPlayingBadge()
                    ListenTogetherNowPlayingBadge()
                }

                FadingTrackText(text: Text(verbatim: song.artistText))
                    .font((compact ? Font.subheadline : .title3).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.64))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)

            NowPlayingSongActions(song: song, portrait: true)
                .fixedSize()
                .padding(.trailing, -6)
        }
    }
}

/// Keep the full label for VoiceOver. Fade only the overflowing end of long titles.
private struct FadingTrackText: View {
    let text: Text

    var body: some View {
        ViewThatFits(in: .horizontal) {
            text.fixedSize(horizontal: true, vertical: false)
            Text(" ")
                .hidden()
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    text.fixedSize(horizontal: true, vertical: false)
                }
                .mask {
                    HStack(spacing: 0) {
                        Color.white
                        LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 18)
                    }
                }
        }
        .lineLimit(1)
    }
}

struct NowPlayingLandscapeSongHeader: View {
    let song: Song
    let onExpandLyrics: (() -> Void)?

    init(
        song: Song,
        onExpandLyrics: (() -> Void)? = nil
    ) {
        self.song = song
        self.onExpandLyrics = onExpandLyrics
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    song.markedTitle
                        .font(.headline)
                        .lineLimit(1)
                        .layoutPriority(1)

                    HeartModeNowPlayingBadge()
                    ListenTogetherNowPlayingBadge()
                }

                Text(song.artistText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.64))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onExpandLyrics {
                Button(action: onExpandLyrics) {
                    Image(
                        systemName:
                            "arrow.up.left.and.arrow.down.right"
                    )
                    .font(.title3.weight(.medium))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.13), in: .circle)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ui.settings.skyline.title")
            }

            NowPlayingSongActions(song: song)
        }
        .frame(height: 52)
    }
}
