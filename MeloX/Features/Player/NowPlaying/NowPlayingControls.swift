import AVFoundation
import AVKit
import MediaPlayer
import MelismaControls
import UIKit
import SwiftUI

struct NowPlayingProgressControl: View {
    @State private var scrub = PlaybackScrub()
    @Environment(PlayerStore.self) private var player

    let song: Song
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let editing = scrub.isEditing
        let position = scrub.position(for: player)
        VStack(spacing: 0) {
            PlaybackSeekSurface(
                player: player, scrub: scrub, maximum: progressMaximum,
                spokenValue: L10n.format("ui.player.progress_accessibility",
                                         formatTime(position), formatTime(progressMaximum))
            )
            .frame(height: 44)
            .padding(.top, -8)
            .overlay {
                GeometryReader { proxy in
                    let fraction = min(max(position / progressMaximum, 0), 1)
                    HStack(spacing: 0) {
                        Color.white.opacity(editing ? 1 : 0.60)
                            .frame(width: proxy.size.width * fraction)
                        Color.white.opacity(0.24)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 7)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            HStack {
                Text(formatTime(position))

                Spacer()

                Text("−\(formatTime(max(progressMaximum - position, 0)))")
            }
            .foregroundStyle(.white.opacity(editing ? 1 : 0.44))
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
        .preference(key: PlaybackSeekingKey.self, value: editing)
        .onChange(of: song.id) { scrub.cancel() }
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

nonisolated struct PlaybackSeekingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct PlaybackSeekSurface: UIViewRepresentable {
    let player: PlayerStore
    let scrub: PlaybackScrub
    let maximum: TimeInterval
    let spokenValue: String

    func makeUIView(context: Context) -> PlaybackSeekControl {
        let control = PlaybackSeekControl(frame: .zero)
        control.isAccessibilityElement = true
        control.accessibilityLabel = L10n.string("ui.player.progress")
        control.accessibilityTraits = .adjustable
        return control
    }

    func updateUIView(_ control: PlaybackSeekControl, context: Context) {
        control.scrub = scrub
        control.player = player
        control.maximum = maximum
        control.accessibilityValue = spokenValue
    }
}

/// The entire track accepts touches, including the unplayed portion.
/// Keep the decoder running while previewing and commit only on release.
final class PlaybackSeekControl: UIControl {
    weak var player: PlayerStore?
    var scrub: PlaybackScrub?
    var maximum: TimeInterval = 1

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        begin(at: touch.location(in: self).x)
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        move(to: touch.location(in: self).x)
        return scrub?.isEditing == true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        finish(at: touch?.location(in: self).x)
    }

    override func cancelTracking(with event: UIEvent?) {
        scrub?.cancel()
        super.cancelTracking(with: event)
    }

    func begin(at x: CGFloat) -> Bool {
        guard let player, player.currentSong != nil, let scrub, bounds.width > 0 else { return false }
        scrub.editing(true, player: player)
        move(to: x)
        return true
    }

    func move(to x: CGFloat) {
        guard let player, let scrub, scrub.isEditing, bounds.width > 0 else { return }
        let fraction = min(max(x / bounds.width, 0), 1)
        scrub.binding(for: player, maximum: maximum, seeksOutsideDrag: false).wrappedValue =
            maximum * Double(effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 - fraction : fraction)
    }

    func finish(at x: CGFloat?) {
        guard let x, let player, let scrub, scrub.isEditing else {
            scrub?.cancel()
            return
        }
        move(to: x)
        scrub.editing(false, player: player)
    }

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(stepBack)),
         UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(stepForward))]
    }

    override func accessibilityIncrement() { stepForward() }
    override func accessibilityDecrement() { stepBack() }
    @objc private func stepForward() { adjust(10) }
    @objc private func stepBack() { adjust(-10) }

    private func adjust(_ offset: TimeInterval) {
        guard let player, scrub?.isEditing == false else { return }
        player.seek(to: min(max(player.progress + offset, 0), maximum))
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
        // One vector keeps the lettering and the double D aligned, even with Bold Text.
        Image("NowPlayingAtmosWordmark")
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 287.0 / 3.0, height: 13)
            .offset(y: 1)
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

    @Environment(AppSettings.self) private var settings
    var presentation: Presentation = .standard

    @ViewBuilder private var standardButtons: some View {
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
    }

    private var transportConfiguration: MelismaControls.ControlConfiguration {
        .init(
            metrics: .init(hitSize: controlDiameter, playSymbolSize: isTablet ? 30 : 46,
                           skipSymbolSize: isTablet ? 38 : (isPortrait ? 49 : 54)),
            accessibilityLabels: .init(
                play: L10n.string("ui.common.play"), pause: L10n.string("ui.player.pause"),
                previous: L10n.string("ui.player.previous"), next: L10n.string("ui.player.next")
            )
        )
    }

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

            if settings.usesMelismaPresentation {
                let config = transportConfiguration
                MelismaControls.SkipButton(direction: .previous, configuration: config) {
                    Task { await player.previous() }
                }
                Spacer(minLength: isTablet ? 0 : nil)
                MelismaControls.PlayPauseButton(isPlaying: player.showsPauseButton, configuration: config) {
                    player.togglePlayback()
                }
                Spacer(minLength: isTablet ? 0 : nil)
                MelismaControls.SkipButton(direction: .next, configuration: config) {
                    Task { await player.next() }
                }
            } else {
                standardButtons
            }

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

/// Paint in the speaker row's coordinate system. MPVolumeView can inset or
/// vertically offset its slider, including when the output route changes.
final class SystemVolumeTrack: UIView {
    var level: Float = 0 {
        didSet { if level != oldValue { setNeedsDisplay() } }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let rail = CGRect(x: bounds.minX, y: bounds.midY - 3.5, width: bounds.width, height: 7)
        let amount = CGFloat(min(1, max(0, level)))
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let scale = max(1, contentScaleFactor)
        let split = (rail.width * (rtl ? 1 - amount : amount) * scale).rounded() / scale
        let (left, right) = rail.divided(atDistance: split, from: .minXEdge)
        context.saveGState()
        UIBezierPath(roundedRect: rail, cornerRadius: 3.5).addClip()
        context.setFillColor(UIColor.white.withAlphaComponent(rtl ? 0.24 : 0.62).cgColor)
        context.fill(left)
        context.setFillColor(UIColor.white.withAlphaComponent(rtl ? 0.62 : 0.24).cgColor)
        context.fill(right)
        context.restoreGState()
    }
}

final class AlignedSystemVolumeView: UIView {
    let volumeView = MPVolumeView()
    let track = SystemVolumeTrack()
    private weak var observedSlider: UISlider?
    private var outputObservation: NSKeyValueObservation?

    func configureTrack() {
        track.frame = bounds
        track.isOpaque = false
        track.isHidden = true
        track.isUserInteractionEnabled = false
        track.contentMode = .redraw
        addSubview(track)

        volumeView.frame = bounds
        volumeView.backgroundColor = .clear
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = UIColor.white.withAlphaComponent(0.62)
        addSubview(volumeView)

        // Leave the native touch surface, VoiceOver and fixed-output message
        // intact. A nil image would restore the stock thumb or track.
        let thumb = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 32))
            .image { _ in }.withRenderingMode(.alwaysOriginal)
        let clear = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 7))
            .image { _ in }.withRenderingMode(.alwaysOriginal)
        let states: [UIControl.State] = [.normal, .highlighted, .selected, .disabled,
                                         .focused, [.selected, .highlighted]]
        for state in states {
            volumeView.setVolumeThumbImage(thumb, for: state)
            volumeView.setMinimumVolumeSliderImage(clear, for: state)
            volumeView.setMaximumVolumeSliderImage(clear, for: state)
        }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refreshOutput(_:)),
                           name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(refreshOutput(_:)),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        outputObservation = nil
        guard window != nil else { return }
        outputObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.syncVolume() }
        }
        setNeedsLayout()
    }

    @objc private nonisolated func refreshOutput(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.syncVolume()
            self?.setNeedsLayout()
        }
    }

    private func syncVolume() {
        guard observedSlider?.isTracking != true else { return }
        track.level = AVAudioSession.sharedInstance().outputVolume
        if track.isHidden != (adjustableSlider == nil) { setNeedsLayout() }
    }

    @objc private func volumeChanged(_ slider: UISlider) {
        // While tracking, the system volume observation can trail the finger.
        track.level = slider.value
    }

    var adjustableSlider: UISlider? {
        func findSlider(in view: UIView) -> UISlider? {
            guard !view.isHidden, view.alpha > 0.01, view.isUserInteractionEnabled else { return nil }
            if let slider = view as? UISlider { return slider.isEnabled ? slider : nil }
            for child in view.subviews {
                if let slider = findSlider(in: child) { return slider }
            }
            return nil
        }
        return findSlider(in: volumeView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = bounds
        volumeView.frame = bounds
        volumeView.layoutIfNeeded()
        let slider = adjustableSlider
        track.isHidden = slider == nil
        if observedSlider !== slider {
            observedSlider?.removeTarget(self, action: #selector(volumeChanged(_:)), for: .valueChanged)
            observedSlider = slider
            slider?.addTarget(self, action: #selector(volumeChanged(_:)), for: .valueChanged)
            syncVolume()
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        // Retain the full 32pt hit area even when UIKit insets its slider.
        guard let hit, let slider = adjustableSlider, slider.isDescendant(of: hit) else { return hit }
        return slider
    }
}

private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> AlignedSystemVolumeView {
        let volumeView = AlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 32)
        )
        volumeView.configureTrack()
        return volumeView
    }

    func updateUIView(_ volumeView: AlignedSystemVolumeView, context: Context) {}

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: AlignedSystemVolumeView,
        context: Context
    ) -> CGSize? {
        CGSize(
            width: proposal.width ?? 200,
            height: 32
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
