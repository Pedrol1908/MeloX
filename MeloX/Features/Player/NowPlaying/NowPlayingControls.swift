import AVKit
import MediaPlayer
import SwiftUI

struct NowPlayingProgressControl: View {
    @State private var scrub = PlaybackScrub()
    @Environment(PlayerStore.self) private var player

    let song: Song
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let editing = scrub.isEditing
        let position = scrub.position(for: player)
        let edge = editing ? -8.25 : 0.0
        VStack(spacing: 0) {
            Slider(
                value: scrub.binding(for: player, maximum: progressMaximum),
                in: 0...progressMaximum,
                onEditingChanged: { scrub.editing($0, player: player) }
            )
            // Keep native gesture cancellation, VoiceOver and keyboard seeking.
            // Draw one clipped track so the system's expanding track cannot show through.
            .sliderThumbVisibility(.hidden)
            .mask { Color.clear }
            .frame(height: 36)
            .contentShape(.rect)
            .overlay {
                GeometryReader { proxy in
                    let fraction = min(max(position / progressMaximum, 0), 1)
                    HStack(spacing: 0) {
                        Color.white.opacity(editing ? 1 : 0.60)
                            .frame(width: proxy.size.width * fraction)
                        Color.white.opacity(editing ? 0.26 : 0.24)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: editing ? 16.67 : 7)
                .padding(.horizontal, edge)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityLabel("ui.player.progress")
            .accessibilityValue(
                L10n.format(
                    "ui.player.progress_accessibility",
                    formatTime(scrub.position(for: player)),
                    formatTime(progressMaximum)
                )
            )

            HStack {
                Text(formatTime(position))

                Spacer()

                Text("−\(formatTime(max(progressMaximum - position, 0)))")
            }
            .foregroundStyle(.white.opacity(editing ? 1 : 0.44))
            .padding(.horizontal, edge)
            .offset(y: editing ? 3.5 : 0)
            .overlay {
                Group {
                    if player.isAutoMixTransitioning {
                        NowPlayingAutoMixStatus()
                    } else {
                        NowPlayingQualityMenu()
                            .scaleEffect(editing ? 1.05 : 1)
                    }
                }
                .animation(
                    .smooth(duration: 0.25),
                    value: player.isAutoMixTransitioning
                )
            }
            .font(.system(size: 12, weight: .heavy).monospacedDigit())
            .frame(height: 16)
            .offset(y: -5)
        }
        .frame(height: NowPlayingPortraitLayout.progressHeight)
        .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: editing)
        .onDisappear { scrub.cancel() }
    }

    private var progressMaximum: TimeInterval {
        max(player.duration, TimeInterval(song.durationMS) / 1_000, 1)
    }

    private func formatTime(_ value: TimeInterval) -> String {
        guard value.isFinite else { return "0:00" }
        let seconds = max(0, Int(value))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct NowPlayingAutoMixStatus: View {
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform")
                .font(.system(size: 9, weight: .semibold))
                .symbolEffect(
                    .variableColor.iterative,
                    options: .repeating.speed(1.2),
                    isActive:
                        !accessibilityReduceMotion
                            && player.isAutoMixTransitioning
                )

            Text("ui.player.mixing")
                .fontWeight(.medium)

            ProgressView(
                value:
                    player.autoMixTransitionProgress
                        ?? 0
            )
            .progressViewStyle(.linear)
            .tint(.white)
            .frame(width: 30)

            Text(L10n.percentagePoints(Double(progressPercent)))
                .monospacedDigit()
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            .white.opacity(0.16),
            in: .rect(cornerRadius: 7)
        )
        .foregroundStyle(.white.opacity(0.86))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ui.player.automix_active")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if let songName =
            player.autoMixIncomingSongName {
            return L10n.format(
                "ui.player.transitioning_to",
                songName,
                progressPercent
            )
        }
        return L10n.percentagePoints(Double(progressPercent))
    }

    private var progressPercent: Int {
        Int(
            (
                player.autoMixTransitionProgress
                    ?? 0
            ) * 100
        )
    }
}

private struct NowPlayingQualityMenu: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(NeteaseAPI.self) private var api

    var body: some View {
        Menu {
            if settings.decorativeAtmosBadge,
               player.effectivePlaybackQuality != nil || player.hasAtmosSource {
                Text(L10n.format("ui.player.source_quality", sourceQualityTitle))
                Divider()
            }
            if player.availablePlaybackQualities.isEmpty {
                Text("ui.player.loading_quality")
            } else {
                Picker("ui.player.quality", selection: qualityBinding) {
                    ForEach(player.availablePlaybackQualities) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
            }
        } label: {
            Group {
                if settings.decorativeAtmosBadge || player.hasAtmosSource {
                    NowPlayingAtmosBadge()
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                        Text(verbatim: sourceQualityTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .foregroundStyle(.white.opacity(0.43))
            .frame(minWidth: 78, maxWidth: 156, minHeight: 28)
            .contentShape(.rect)
        }
        .tint(.white)
        .accessibilityLabel("ui.player.playback_quality")
        .accessibilityValue(sourceQualityTitle)
        .accessibilityHint("ui.player.quality_hint")
    }

    private var sourceQualityTitle: String {
        if player.hasAtmosSource { return "Dolby Atmos" }
        return player.effectivePlaybackQuality?.title ?? L10n.string("ui.player.quality")
    }

    private var qualityBinding: Binding<MusicQuality> {
        Binding(
            get: {
                api.isCellularData
                    ? settings.cellularQuality
                    : settings.quality
            },
            set: { player.selectPlaybackQuality($0) }
        )
    }
}

/// Only the visual label changes. The menu and VoiceOver always read the source quality.
private struct NowPlayingAtmosBadge: View {
    var body: some View {
        HStack(spacing: 2.5) {
            HStack(spacing: 1.5) {
                UnevenRoundedRectangle(bottomTrailingRadius: 5, topTrailingRadius: 5, style: .circular)
                    .frame(width: 6.25, height: 10)
                UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5, style: .circular)
                    .frame(width: 6.25, height: 10)
            }
            Text(verbatim: "Dolby Atmos")
                .font(.system(size: 13.5, weight: .regular, design: .rounded))
                .tracking(-0.12)
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

struct NowPlayingTransportControls: View {
    enum Presentation {
        case standard
        case portrait
        case tablet
    }

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    var presentation: Presentation = .standard

    private var isTablet: Bool { presentation == .tablet }
    private var isPortrait: Bool { presentation == .portrait }
    private var controlDiameter: CGFloat { isTablet ? 44 : 64 }

    var body: some View {
        HStack(spacing: isTablet || isPortrait ? 0 : nil) {
            if isTablet {
                Button(action: player.toggleShuffle) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(player.isShuffled ? .red : .white.opacity(0.58))
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    player.isShuffled
                        ? L10n.string("ui.player.shuffle_off")
                        : L10n.string("ui.player.shuffle_on")
                )
                .accessibilityAddTraits(player.isShuffled ? .isSelected : [])
            }

            if !isPortrait { Spacer(minLength: isTablet ? 0 : nil) }

            Button {
                Task { await player.previous() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: isTablet ? 24 : (isPortrait ? 28.5 : 34), weight: .medium))
                    .frame(width: controlDiameter, height: controlDiameter)
                    .contentShape(.circle)
            }
            .buttonStyle(
                NowPlayingTransportButtonStyle(
                    reducesMotion: accessibilityReduceMotion,
                    diameter: controlDiameter
                )
            )
            .accessibilityLabel("ui.player.previous")

            Spacer(minLength: isTablet ? 0 : nil)

            Button {
                player.togglePlayback()
            } label: {
                Image(systemName: player.showsPauseButton ? "pause.fill" : "play.fill")
                    .font(.system(size: isTablet ? 30 : (isPortrait ? (player.showsPauseButton ? 47.5 : 42) : 48), weight: .medium))
                    .contentTransition(accessibilityReduceMotion ? .identity : .symbolEffect(.replace))
                    .animation(accessibilityReduceMotion ? nil : .snappy(duration: 0.2), value: player.showsPauseButton)
                .frame(width: controlDiameter, height: controlDiameter)
                .contentShape(.circle)
            }
            .buttonStyle(
                NowPlayingTransportButtonStyle(
                    reducesMotion: accessibilityReduceMotion,
                    diameter: controlDiameter
                )
            )
            .accessibilityLabel(
                player.showsPauseButton
                    ? L10n.string("ui.player.pause")
                    : L10n.string("ui.common.play")
            )

            Spacer(minLength: isTablet ? 0 : nil)

            Button {
                Task { await player.next() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: isTablet ? 24 : (isPortrait ? 28.5 : 34), weight: .medium))
                    .frame(width: controlDiameter, height: controlDiameter)
                    .contentShape(.circle)
            }
            .buttonStyle(
                NowPlayingTransportButtonStyle(
                    reducesMotion: accessibilityReduceMotion,
                    diameter: controlDiameter
                )
            )
            .accessibilityLabel("ui.player.next")

            if !isPortrait { Spacer(minLength: isTablet ? 0 : nil) }

            if isTablet {
                Button(action: player.cycleRepeatMode) {
                    Image(systemName: player.repeatMode.systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.58) : .red)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.repeatMode.accessibilityTitle)
                .accessibilityAddTraits(player.repeatMode == .off ? [] : .isSelected)
            }
        }
        .padding(.horizontal, isPortrait ? 27.25 : 0)
        .frame(height: isTablet ? 52 : NowPlayingPortraitLayout.transportHeight)
    }
}

struct NowPlayingVolumeControl: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 12) {
            if settings.playerVolumeControlMode != .hidden {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 13)
                volumeSlider
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .layoutPriority(1)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 23)
            }
            if !settings.floatingLyrics.usesAirPlaySlot || player.currentSong?.isPodcastProgram == true {
                AudioRoutePicker().frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white.opacity(0.62))
    }

    @ViewBuilder
    private var volumeSlider: some View {
        switch settings.playerVolumeControlMode {
        case .hidden:
            EmptyView()
        case .independent:
            Slider(
                value: Binding(
                    get: { player.volume },
                    set: { player.setVolume($0) }
                ),
                in: 0...1
            )
            .sliderThumbVisibility(.hidden)
            .tint(.white.opacity(0.62))
            .accessibilityLabel("ui.player.volume")
        case .system:
            SystemVolumeSlider()
                .accessibilityLabel("ui.player.system_volume")
        }
    }
}

struct AudioRoutePicker: UIViewRepresentable {
    var usesDeviceIcon = false

    func makeUIView(context: Context) -> AVRoutePickerView {
        AVRoutePickerView()
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        // Keep the real route picker in charge of taps and accessibility.
        picker.tintColor = usesDeviceIcon ? .clear : .white
        picker.activeTintColor = usesDeviceIcon ? .clear : .systemPink
    }
}

private final class AlignedSystemVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        bounds
    }
}

private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> AlignedSystemVolumeView {
        let volumeView = AlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 32)
        )
        volumeView.backgroundColor = .clear
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
        return volumeView
    }

    func updateUIView(
        _ volumeView: AlignedSystemVolumeView,
        context: Context
    ) {
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: AlignedSystemVolumeView,
        context: Context
    ) -> CGSize? {
        CGSize(
            width: proposal.width ?? 200,
            height: proposal.height ?? 32
        )
    }
}

struct NowPlayingPageSelector: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    @Binding var page: NowPlayingPage

    var body: some View {
        Group {
            if player.currentSong?.isPodcastProgram == true {
                HStack {
                    Spacer()

                    pageButton(
                        page: .queue,
                        systemImage: "list.bullet",
                        accessibilityLabel: L10n.string("ui.player.queue"),
                        badgeSystemImage:
                            page == .queue
                                ? nil
                                : player.queueModeBadgeSystemImage
                    )

                    Spacer()
                }
            } else {
                HStack {
                    pageButton(
                        page: .lyrics,
                        systemImage: "quote.bubble",
                        accessibilityLabel: L10n.string("ui.settings.lyrics.title")
                    )

                    if settings.floatingLyrics.usesAirPlaySlot {
                        NowPlayingAudioOutput()
                    } else {
                        Spacer()
                        if settings.floatingLyrics.showsPlayerButton {
                            FloatingLyricsButton()
                            Spacer()
                        }
                    }

                    pageButton(
                        page: .queue,
                        systemImage: "list.bullet",
                        accessibilityLabel: L10n.string("ui.player.queue"),
                        badgeSystemImage:
                            page == .queue
                                ? nil
                                : player.queueModeBadgeSystemImage
                    )
                }
            }
        }
        .padding(.horizontal, 28.5)
        .foregroundStyle(.white.opacity(0.68))
        .frame(height: NowPlayingPortraitLayout.selectorHeight)
    }

    private func pageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String,
        badgeSystemImage: String? = nil
    ) -> some View {
        let isSelected = page == destination

        return Button {
            let targetPage: NowPlayingPage =
                isSelected ? .artwork : destination
            withAnimation(
                accessibilityReduceMotion
                    ? nil
                    : NowPlayingPageTransition
                        .selectionAnimation(
                            from: page,
                            to: targetPage
                        )
            ) {
                page = targetPage
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.system(size: 21, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(isSelected ? .black.opacity(0.72) : .white.opacity(0.64))
                    .background(.white.opacity(isSelected ? 0.62 : 0), in: .circle)
                    .frame(width: 44, height: 44)

                if let badgeSystemImage {
                    Image(systemName: badgeSystemImage)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(.white.opacity(0.13), in: .circle)
                        .offset(x: 8, y: -6)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
