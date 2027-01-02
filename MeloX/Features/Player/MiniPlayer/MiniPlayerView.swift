import SwiftUI

struct MiniPlayerView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(PlayerStore.self) private var player

    let artworkTransitionID: String
    let artworkTransitionNamespace: Namespace.ID
    let onExpand: () -> Void
    @State private var artworkTint = Color.clear
    @State private var showsPreparation = false

    var body: some View {
        if let song = player.currentSong {
            HStack(spacing: isInline ? 8 : 10) {
                Button(action: onExpand) {
                    HStack(spacing: isInline ? 8 : 10) {
                        ZStack {
                            ArtworkImage(url: song.album?.artworkURL, cornerRadius: 6, showsProgress: false)
                                .frame(width: artworkSize, height: artworkSize)
                                .id(song.id)
                                .transition(songTransition)
                        }
                        .frame(width: artworkSize, height: artworkSize)
                        .clipShape(.rect(cornerRadius: 6))
                        .matchedTransitionSource(id: artworkTransitionID, in: artworkTransitionNamespace)

                        VStack(alignment: .leading, spacing: 1) {
                            song.markedTitle
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            if !isInline {
                                Text(showsPreparation && player.isLoading && player.showsPauseButton
                                     ? song.artistText + " · " + L10n.string("ui.player.preparing_short")
                                     : song.artistText)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .id(song.id)
                        .transition(songTransition)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                    }
                    .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.28), value: song.id)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: song.accessibleName))
                .accessibilityValue(Text(verbatim: song.artistText))
                .accessibilityIdentifier(isInline ? "mini-player-inline" : "mini-player-expanded")

                Button {
                    player.togglePlayback()
                } label: {
                    Image(systemName: player.showsPauseButton ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .contentTransition(accessibilityReduceMotion ? .identity : .symbolEffect(.replace))
                        .animation(accessibilityReduceMotion ? nil : .snappy(duration: 0.2), value: player.showsPauseButton)
                        .frame(width: 36, height: 36)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.showsPauseButton ? L10n.string("ui.player.pause") : L10n.string("ui.common.play"))

                if !isInline {
                    Button {
                        Task { await player.next() }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title3.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ui.player.next")
                }
            }
            .padding(.horizontal, isInline ? 8 : 12)
            .padding(.vertical, isInline ? 3 : 6)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .background {
                LinearGradient(colors: [artworkTint.opacity(0.24), artworkTint.opacity(0.07), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .clipShape(Capsule())
            }
            .libraryLoad(id: song.album?.artworkURL) { url in
                Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    // Avoid competing with audio for short-lived tracks during fast skipping.
                    try? await Task.sleep(for: .milliseconds(320))
                    guard !Task.isCancelled else { return }
                    let rgb = await ArtworkAccentColorProvider.shared.detailPalette(for: url).accentRGB
                    guard !Task.isCancelled else { return }
                    withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.38)) {
                        artworkTint = Color(red: rgb.x, green: rgb.y, blue: rgb.z)
                    }
                }
            }
            .onChange(of: song.album?.artworkURL) { _, url in
                if url == nil { artworkTint = .clear }
            }
            .libraryLoad(id: player.isLoading ? song.id : nil) { _ in
                Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    showsPreparation = false
                    guard player.isLoading else { return }
                    try? await Task.sleep(for: .milliseconds(280))
                    guard !Task.isCancelled else { return }
                    showsPreparation = true
                }
            }
            .simultaneousGesture(trackSwipeGesture)
            .accessibilityAction(named: L10n.string("ui.player.previous")) {
                Task { await player.previous() }
            }
            .accessibilityAction(named: L10n.string("ui.player.next")) {
                Task { await player.next() }
            }
        }
    }

    private var songTransition: AnyTransition {
        if accessibilityReduceMotion { return .identity }
        return .asymmetric(
            insertion: .offset(x: 22).combined(with: .opacity),
            removal: .offset(x: -22).combined(with: .opacity)
        )
    }

    private var isInline: Bool {
        placement == .inline
    }

    private var artworkSize: CGFloat {
        isInline ? 30 : 40
    }

    private var trackSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 28)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if value.translation.width < 0 {
                    Task { await player.next() }
                } else {
                    Task { await player.previous() }
                }
            }
    }
}
