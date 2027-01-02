import AVFoundation
import AVKit
import MediaPlayer
import MelismaControls
import UIKit
import UIKit.UIGestureRecognizerSubclass
import SwiftUI

private enum PlayerTrackStyle {
    static let restingHeight: CGFloat = 7
    static let extraHeight: CGFloat = 10
    static let extraWidth: CGFloat = 0.05

    static func animation(pressed: Bool) -> Animation {
        pressed ? .smooth(duration: 0.20) : .spring(duration: 0.30, bounce: 0.16)
    }
}

/// The visible capsule expands independently of the touch coordinates.
private struct PlayerTrackRail: View {
    let fraction: CGFloat
    let pressed: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * (pressed ? 1 + PlayerTrackStyle.extraWidth : 1)
            HStack(spacing: 0) {
                Color.white.opacity(pressed ? 1 : 0.62)
                    .frame(width: width * min(max(fraction, 0), 1))
                Color.white.opacity(0.24)
            }
            .frame(width: width, height: PlayerTrackStyle.restingHeight + (pressed ? PlayerTrackStyle.extraHeight : 0))
            .clipShape(Capsule())
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Claim only touches that start on a slider, before the full-screen zoom
/// transition decides to dismiss. Keep native UIControl tracking intact.
private final class PlayerTrackGesture: UIGestureRecognizer {
    private var finger: UITouch?

    convenience init(owner: Any? = nil, handler: Selector? = nil) {
        self.init(target: owner, action: handler)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard finger == nil else {
                ignore(touch, for: event)
                continue
            }
            finger = touch
            state = .began
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) { state = .ended }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .cancelled
    }

    override func reset() {
        finger = nil
        super.reset()
    }

    private func isParentPan(_ other: UIGestureRecognizer) -> Bool {
        guard other is UIPanGestureRecognizer, let parent = other.view, let view else { return false }
        return parent !== view && view.isDescendant(of: parent)
    }

    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        isParentPan(other) || super.shouldBeRequiredToFail(by: other)
    }

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        !isParentPan(other) && super.canBePrevented(by: other)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool {
        if let local = other.view, let view, local.isDescendant(of: view) { return false }
        return super.canPrevent(other)
    }
}

struct NowPlayingProgressControl: View {
    @Environment(PlaybackScrub.self) private var sharedScrub: PlaybackScrub?
    @State private var localScrub = PlaybackScrub()
    private var scrub: PlaybackScrub { sharedScrub ?? localScrub }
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
                PlayerTrackRail(fraction: position / progressMaximum, pressed: editing)
            }

            HStack {
                Text(formatTime(position))
                    .offset(x: editing ? -8 : 0, y: editing ? 3 : 0)

                Spacer()

                Text("−\(formatTime(max(progressMaximum - position, 0)))")
                    .offset(x: editing ? 8 : 0, y: editing ? 3 : 0)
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
        .animation(reduceMotion ? nil : PlayerTrackStyle.animation(pressed: editing), value: editing)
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
        control.addGestureRecognizer(PlayerTrackGesture(owner: nil))
        control.accessibilityIdentifier = "MeowX.seek"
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

    // The touch origin and scale stay fixed even if the rail grows under the finger.
    private struct Drag {
        let x: CGFloat
        let position: TimeInterval
        let secondsPerPoint: Double
    }
    private var drag: Drag?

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
        drag = nil
        scrub?.cancel()
        super.cancelTracking(with: event)
    }

    func begin(at x: CGFloat) -> Bool {
        guard let player, player.currentSong != nil, let scrub, !scrub.isEditing,
              x.isFinite, bounds.width > 0, maximum.isFinite, maximum > 0 else { return false }
        let current = player.progress
        guard current.isFinite else { return false }
        let origin = min(max(current, 0), maximum)
        let sign = effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1.0 : 1.0
        drag = Drag(x: x, position: origin, secondsPerPoint: sign * maximum / Double(bounds.width))
        // Holding the thumb freezes just the labels. Audio and lyrics keep running.
        scrub.editing(true, player: player, holding: origin)
        return true
    }

    func move(to x: CGFloat) {
        guard let drag, let player, let scrub, scrub.isEditing, x.isFinite else { return }
        let dx = x - drag.x
        guard scrub.preview != nil || abs(dx) >= 2 else { return }
        let time = min(max(drag.position + Double(dx) * drag.secondsPerPoint, 0), maximum)
        if scrub.preview == nil && time == drag.position { return }
        scrub.binding(for: player, maximum: maximum, seeksOutsideDrag: false).wrappedValue = time
    }

    func finish(at x: CGFloat?) {
        defer { drag = nil }
        guard let x, x.isFinite, let player, let scrub, scrub.isEditing else {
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
                        .foregroundStyle(player.isShuffled ? Color.accentColor : .white.opacity(0.58))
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
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.58) : Color.accentColor)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var adjusting = false

    var body: some View {
        HStack(spacing: 12) {
            if settings.playerVolumeControlMode != .hidden {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 13)
                    .offset(x: adjusting ? -7.5 : 0)
                volumeSlider
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .layoutPriority(1)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 23)
                    .offset(x: adjusting ? 7.5 : 0)
            }
            if !settings.floatingLyrics.usesAirPlaySlot || player.currentSong?.isPodcastProgram == true {
                AudioRoutePicker().frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white.opacity(adjusting ? 1 : 0.62))
        .animation(reduceMotion ? nil : PlayerTrackStyle.animation(pressed: adjusting), value: adjusting)
        .preference(key: PlaybackSeekingKey.self, value: adjusting)
        .onChange(of: settings.playerVolumeControlMode) { adjusting = false }
        .onDisappear { adjusting = false }
    }

    @ViewBuilder
    private var volumeSlider: some View {
        switch settings.playerVolumeControlMode {
        case .hidden:
            EmptyView()
        case .independent:
            IndependentVolumeSurface(player: player, adjusting: $adjusting)
                .overlay { PlayerTrackRail(fraction: player.volume, pressed: adjusting) }
        case .system:
            SystemVolumeSlider(adjusting: $adjusting, expansion: adjusting ? 1 : 0)
                .accessibilityLabel("ui.player.system_volume")
        }
    }
}

private struct IndependentVolumeSurface: UIViewRepresentable {
    let player: PlayerStore
    @Binding var adjusting: Bool

    func makeUIView(context: Context) -> IndependentVolumeControl {
        let control = IndependentVolumeControl(frame: .zero)
        control.isAccessibilityElement = true
        control.accessibilityIdentifier = "MeowX.volume"
        control.accessibilityLabel = L10n.string("ui.player.volume")
        control.accessibilityTraits = .adjustable
        control.addGestureRecognizer(PlayerTrackGesture(owner: nil))
        return control
    }

    func updateUIView(_ control: IndependentVolumeControl, context: Context) {
        control.player = player
        control.adjusting = $adjusting
        control.accessibilityValue = player.volume.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// Only horizontal travel changes volume. The painted capsule expands under
/// the finger, but its unexpanded touch width stays fixed for the gesture.
class RelativeVolumeControl: UIControl {
    private struct Drag {
        let startX: CGFloat
        let level: Double
        let signedWidth: CGFloat
        var lastLevel: Double?
    }

    var adjusting: Binding<Bool>?
    private var drag: Drag?
    var currentLevel: Double? { nil }
    func writeLevel(_ level: Double) {}
    func didFinishDrag(changed: Bool) {}

    func startDrag(at x: CGFloat) -> Bool {
        guard drag == nil, x.isFinite, bounds.width > 0,
              let level = currentLevel, level.isFinite else { return false }
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        drag = Drag(startX: x, level: level, signedWidth: rtl ? -bounds.width : bounds.width)
        adjusting?.wrappedValue = true
        return true
    }

    func moveDrag(to x: CGFloat) {
        guard var active = drag, x.isFinite else { return }
        let dx = x - active.startX
        // Ignore touch jitter on a stationary press. After a drag starts,
        // returning to the initial point must restore the exact starting level.
        guard active.lastLevel != nil || abs(dx) >= 2 else { return }
        let level = min(1, max(0, active.level + Double(dx / active.signedWidth)))
        guard level != (active.lastLevel ?? active.level) else { return }
        active.lastLevel = level
        drag = active
        writeLevel(level)
    }

    func finishDrag(cancelled: Bool) {
        guard let active = drag else { return }
        drag = nil
        adjusting?.wrappedValue = false
        if !cancelled { didFinishDrag(changed: active.lastLevel != nil) }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        startDrag(at: touch.location(in: self).x)
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        moveDrag(to: touch.location(in: self).x)
        return drag != nil
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        // Lifting a stationary finger must never commit a new value.
        if drag?.lastLevel != nil, let touch { moveDrag(to: touch.location(in: self).x) }
        finishDrag(cancelled: false)
    }

    override func cancelTracking(with event: UIEvent?) {
        finishDrag(cancelled: true)
        super.cancelTracking(with: event)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { finishDrag(cancelled: true) }
    }
}

private final class IndependentVolumeControl: RelativeVolumeControl {
    weak var player: PlayerStore?
    override var currentLevel: Double? { player?.volume }
    override func writeLevel(_ level: Double) { player?.setVolume(level) }

    override func accessibilityIncrement() { if let player { player.setVolume(player.volume + 0.05) } }
    override func accessibilityDecrement() { if let player { player.setVolume(player.volume - 0.05) } }
}

struct AudioRoutePicker: UIViewRepresentable {
    var usesDeviceIcon = false

    func makeUIView(context: Context) -> AVRoutePickerView {
        AVRoutePickerView()
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        // Keep the real route picker in charge of taps and accessibility.
        picker.tintColor = usesDeviceIcon ? .clear : .white
        picker.activeTintColor = usesDeviceIcon ? .clear : .systemBlue
    }
}

/// Paint in the speaker row's coordinate system. MPVolumeView can inset or
/// vertically offset its slider, including when the output route changes.
final class SystemVolumeTrack: UIView {
    var expansion: CGFloat = 0 {
        didSet { if expansion != oldValue { setNeedsDisplay() } }
    }
    var level: Float = 0 {
        didSet { if level != oldValue { setNeedsDisplay() } }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let height = PlayerTrackStyle.restingHeight + PlayerTrackStyle.extraHeight * expansion
        let rail = CGRect(x: bounds.minX, y: bounds.midY - height / 2, width: bounds.width, height: height)
        let solid = 0.62 + 0.38 * min(1, max(0, expansion))
        let amount = CGFloat(min(1, max(0, level)))
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let scale = max(1, contentScaleFactor)
        let split = (rail.width * (rtl ? 1 - amount : amount) * scale).rounded() / scale
        let (left, right) = rail.divided(atDistance: split, from: .minXEdge)
        context.saveGState()
        UIBezierPath(roundedRect: rail, cornerRadius: height / 2).addClip()
        context.setFillColor(UIColor.white.withAlphaComponent(rtl ? 0.24 : solid).cgColor)
        context.fill(left)
        context.setFillColor(UIColor.white.withAlphaComponent(rtl ? solid : 0.24).cgColor)
        context.fill(right)
        context.restoreGState()
    }
}

final class AlignedSystemVolumeView: RelativeVolumeControl {
    let volumeView = MPVolumeView()
    let track = SystemVolumeTrack()
    private weak var observedSlider: UISlider?
    private var outputObservation: NSKeyValueObservation?
    private var refreshTask: Task<Void, Never>?
    private var hasSliderLevel = false

    private static let sliderEvents: UIControl.Event = [
        .touchDown, .valueChanged, .touchUpInside, .touchUpOutside, .touchCancel
    ]

    func expandTrack(_ expansion: CGFloat) {
        track.expansion = expansion
        track.frame = bounds.insetBy(dx: -bounds.width * PlayerTrackStyle.extraWidth * expansion / 2, dy: 0)
    }

    override var currentLevel: Double? {
        guard let slider = observedSlider, slider.isEnabled, !slider.isHidden else { return nil }
        return Double(slider.value)
    }

    override func writeLevel(_ level: Double) {
        guard let slider = observedSlider, slider.isEnabled, !slider.isHidden else {
            finishDrag(cancelled: true)
            return
        }
        // Use the mounted system control's own target/actions. Never write
        // playback gain, the audio session or a previously connected route.
        slider.setValue(Float(level), animated: false)
        slider.sendActions(for: .valueChanged)
    }

    override func didFinishDrag(changed: Bool) {
        guard changed else { return }
        observedSlider?.sendActions(for: .touchUpInside)
        scheduleRefresh()
    }

    func configureTrack() {
        track.frame = bounds
        track.isOpaque = false
        track.level = AVAudioSession.sharedInstance().outputVolume
        track.isUserInteractionEnabled = false
        track.contentMode = .redraw
        addSubview(track)

        volumeView.frame = bounds
        volumeView.backgroundColor = .clear
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = UIColor.white.withAlphaComponent(0.62)
        addSubview(volumeView)
        // Direct touches go to the relative control. Keep the native slider
        // accessible for VoiceOver, hardware keys and non-touch adjustments.
        isAccessibilityElement = false
        addGestureRecognizer(PlayerTrackGesture(owner: nil))

        // A nil image would restore the stock thumb or track.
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
        refreshTask?.cancel()
        guard window != nil else { return }
        hasSliderLevel = false
        outputObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.window != nil, self.observedSlider?.isTracking != true else { return }
                self.refreshFromNativeControl()
                self.scheduleRefresh()
            }
        }
        refreshFromNativeControl()
        scheduleRefresh()
        setNeedsLayout()
    }

    @objc private nonisolated func refreshOutput(_ notification: Notification) {
        let routeChanged = notification.name == AVAudioSession.routeChangeNotification
        Task { @MainActor [weak self] in
            guard let self, self.window != nil else { return }
            if routeChanged {
                self.finishDrag(cancelled: true)
                self.hasSliderLevel = false
            }
            self.refreshFromNativeControl()
            self.scheduleRefresh()
            self.setNeedsLayout()
        }
    }

    /// MPVolumeView can create its slider after its host has finished layout.
    /// Recheck after UIKit settles without polling while the player is idle.
    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            for delay in [50, 150, 500] {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard let self, self.window != nil else { return }
                self.refreshFromNativeControl()
            }
        }
    }

    private func refreshFromNativeControl() {
        refreshTrack(in: volumeView, fallback: AVAudioSession.sharedInstance().outputVolume)
    }

    /// The native slider is the source of truth even when playback is paused.
    /// The audio session may keep returning the same old level after every drag.
    func refreshTrack(in source: UIView, fallback: @autoclosure () -> Float) {
        let slider = findSlider(in: source)
        if observedSlider !== slider {
            finishDrag(cancelled: true)
            observedSlider?.removeTarget(self, action: #selector(volumeChanged(_:)), for: Self.sliderEvents)
            observedSlider = slider
            slider?.addTarget(self, action: #selector(volumeChanged(_:)), for: Self.sliderEvents)
        }
        if let slider {
            track.isHidden = false
            volumeChanged(slider)
        } else {
            // An absent or disabled slider alone does not mean fixed output.
            // Keep a visible rail at mute and during transient layout changes.
            track.isHidden = showsOutputMessage(in: source)
            if track.isHidden { hasSliderLevel = false }
            if !hasSliderLevel { track.level = fallback() }
        }
    }

    @objc private func volumeChanged(_ slider: UISlider) {
        guard slider === observedSlider else { return }
        hasSliderLevel = true
        track.level = slider.value
    }

    private func findSlider(in view: UIView) -> UISlider? {
        guard !view.isHidden, view.alpha > 0.01, view.isUserInteractionEnabled else { return nil }
        if let slider = view as? UISlider { return slider.isEnabled ? slider : nil }
        for child in view.subviews {
            if let slider = findSlider(in: child) { return slider }
        }
        return nil
    }

    private func showsOutputMessage(in view: UIView) -> Bool {
        guard !view.isHidden, view.alpha > 0.01, !(view is UISlider) else { return false }
        if let label = view as? UILabel {
            return !label.bounds.isEmpty && label.text?.isEmpty == false
        }
        return view.subviews.contains { showsOutputMessage(in: $0) }
    }

    var adjustableSlider: UISlider? { findSlider(in: volumeView) }

    override func layoutSubviews() {
        super.layoutSubviews()
        expandTrack(track.expansion)
        volumeView.frame = bounds
        volumeView.layoutIfNeeded()
        refreshFromNativeControl()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let hit else { return nil }
        if observedSlider !== adjustableSlider { refreshFromNativeControl() }
        // Let MPVolumeView continue to handle a fixed-output message. When
        // adjustable, the slider must never receive the original touch-down.
        guard observedSlider != nil, bounds.contains(point) else { return hit }
        return self
    }
}

private struct SystemVolumeSlider: UIViewRepresentable, Animatable {
    @Binding var adjusting: Bool
    var expansion: CGFloat

    var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }

    func makeUIView(context: Context) -> AlignedSystemVolumeView {
        let volumeView = AlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 32)
        )
        volumeView.configureTrack()
        return volumeView
    }

    func updateUIView(_ volumeView: AlignedSystemVolumeView, context: Context) {
        volumeView.adjusting = $adjusting
        volumeView.expandTrack(expansion)
    }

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
