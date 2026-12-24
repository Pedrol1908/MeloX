import SwiftUI
import MelismaKit

struct MelismaLyricsSurface {
    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lines: [LyricLine]
    let player: PlayerStore
    let settings: AppSettings
    let active: Bool
    let foreground: Color
    var allowsBlur = true
    var horizontalPadding: Double? = nil
    var isInterfaceHidden = false
    var onInterfaceVisibilityChange: ((Bool) -> Void)? = nil
    var onShareLyric: ((LyricLine) -> Void)? = nil

    final class Coordinator {
        var lines: [LyricLine] = []
        var hasWordTiming = false
        var duration: TimeInterval = 0
        #if os(iOS)
        var interludePolicy: LyricInterludeDetectionPolicy?
        #else
        var countdownEnabled = true
        #endif
        var seekRevision: Int?
        var lyricTapRevision: Int?
        var advance: Double = 0
        var reduceMotion = false
        var player: PlayerStore?
        var hasSeekHandler = false
        #if os(iOS)
        var scrollTracker = LyricsScrollInterfaceVisibilityTracker()
        var isInterfaceHidden = false
        var hideThreshold: CGFloat = 18
        var onInterfaceVisibilityChange: ((Bool) -> Void)?
        var onShareLyric: ((LyricLine) -> Void)?
        var hasUserScrollHandler = false
        var hasLongPressHandler = false
        #endif

        func hasSameLines(as candidate: [LyricLine]) -> Bool {
            guard lines.count == candidate.count else { return false }
            let sameStorage = lines.withUnsafeBufferPointer { lhs in
                candidate.withUnsafeBufferPointer { rhs in
                    lhs.baseAddress == rhs.baseAddress
                }
            }
            if sameStorage { return true }
            return lines == candidate
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private static func melismaFontWeight(for weight: LyricsFontWeight) -> Double {
        switch weight {
        case .light: -0.2
        case .regular: 0.0
        case .medium: 0.2
        case .semibold: 0.4
        case .bold: 0.6
        case .heavy: 0.8
        }
    }

    @MainActor private func update(_ view: LyricsView, state: Coordinator) {
        let becameVisible = active && !view.automaticDisplayUpdates
        if active != view.automaticDisplayUpdates { view.automaticDisplayUpdates = active }
        guard active else { return }

        let color = foreground.resolve(in: environment)
        func ink(_ alpha: Double) -> LyricsColor {
            LyricsColor(Double(color.red), Double(color.green), Double(color.blue), alpha: alpha * Double(color.opacity))
        }
        var config = LyricsConfiguration()
        let profile = settings.appleMusicLyricsMotionProfile
        config.fontName = LyricsConfiguration.systemFontName
        #if os(iOS)
        // Melisma positions each run using its font's ascent. Keep the same
        // baseline for Latin and CJK and let Core Text supply missing glyphs.
        config.fontNameCJK = nil
        #else
        config.fontNameCJK = "PingFang SC"
        #endif
        config.translationFontName = LyricsConfiguration.systemFontName
        config.fontWeight = Self.melismaFontWeight(for: profile == nil ? settings.lyricsFontWeight : .heavy)
        config.translationFontWeight = 0.2
        config.motion.focusInterludeSlot = true
        #if os(iOS)
        // The player already applies the lyric advance to the playback clock.
        // Follow the authored intervals and release each voice when it ends,
        // while bridging brief inter-line breaths (<= 2.0s) so outgoing rows
        // transition directly into the next line instead of shrinking/blurring
        // in place before scrolling away.
        config.timing.enabled = false
        config.timing.bridgeShortGap = 1.8
        config.preserveCompletedHighlight = false
        config.horizontalPadding = horizontalPadding
        config.lineWrapping = .automatic
        config.tapHighlight = true
        config.fontSize = settings.effectiveAppleMusicLyricsPrimaryFontSize
        if profile != nil {
            config.wordFadeWidth = 0.36
            config.motion.highlightAnticipation = reduceMotion ? 0 : 0.075
        }
        // Match Apple Music's ~15pt interlude dots (rendered diameter is
        // `fontSize * 0.3 * interludeDotScale * 0.7`) and promote mid-song
        // interludes into the top focus slot.
        config.interludeDotScale = profile == nil ? 2.25 : 1.95
        config.alignAnchor = .top
        config.alignPosition = profile != nil && horizontalPadding == 32 ? 0.06 : 0.075
        config.springDuration = 0.50
        config.springBounce = 0.34
        config.motion.blurRadius = profile?.nonFocusedBlurRadius ?? settings.lyricsBlurIntensity
        config.motion.maximumBlurRadius = profile?.maximumNonFocusedBlurRadius ?? (2 * settings.lyricsBlurIntensity)
        // Lower overall intensity slightly for `.plusLighter` additive blending
        // and recess non-focused rows to match Apple Music's depth hierarchy.
        config.blendOpacity = 0.88
        config.inactiveRowOpacity = profile == nil ? 0.90 : 0.80
        // Give the 4-stage progressive blur ladder enough duration to show
        // visible optical intermediate states on mobile.
        config.motion.blurTransition = 0.40
        #else
        config.fontSize = settings.lyricsFontSize
        config.interludeDotScale = 1.95
        config.preserveCompletedHighlight = false
        config.motion.blurRadius = profile?.nonFocusedBlurRadius ?? settings.lyricsBlurIntensity
        config.motion.maximumBlurRadius = profile?.maximumNonFocusedBlurRadius ?? (2 * settings.lyricsBlurIntensity)
        config.motion.blurTransition = profile?.focusBlurTransitionDuration ?? 0.12
        #endif
        config.showTranslation = settings.lyricsTranslationEnabled
        config.showRomanization = settings.lyricsRomanizationEnabled
        config.lineTimingOnly = !settings.lyricsWordByWord
        config.spring = !reduceMotion
        config.scale = !reduceMotion
        config.blur = allowsBlur && !reduceMotion && config.motion.blurRadius > 0
        config.glow = settings.lyricsGlowEnabled && !reduceMotion
        // Preserve user-selected sizes and opacity in custom mode. In the
        // preset, keep the translation subordinate to the sung line.
        #if os(iOS)
        let typography = settings.appleMusicLyricsTypographyProfile
        config.translationFontSize = typography?.translationFontSize
            ?? (config.fontSize * settings.lyricsTranslationFontScale)
        config.translationFontWeight = typography == nil ? 0.2 : Self.melismaFontWeight(for: .heavy)
        let translationOpacity = typography == nil ? settings.lyricsTranslationOpacity : 0.48
        #else
        config.translationFontSize = config.fontSize * (profile == nil ? settings.lyricsTranslationFontScale : 0.60)
        let translationOpacity = profile == nil ? settings.lyricsTranslationOpacity : 0.42
        #endif
        config.palette.mainActive = ink(1)
        config.palette.mainInactive = ink(0.34)
        config.palette.lineTimingInactive = config.palette.mainInactive
        config.palette.translation = ink(translationOpacity)
        config.palette.lineTimingSubInactive = config.palette.translation
        config.palette.backgroundActive = ink(0.86)
        config.palette.backgroundInactive = ink(0.55)
        config.palette.backgroundKaraoke = ink(0.9)
        if view.configuration != config { view.configuration = config }
        // The renderer interpolates between the player's published clock samples.
        _ = player.progress
        let changed = !state.hasSameLines(as: lines)
        if changed { state.hasWordTiming = lines.contains(where: \.isSyllableSynced) }
        let advance = settings.effectiveLyricsAdvanceTime(hasSyllableSyncedLyrics: state.hasWordTiming)
        state.advance = advance
        state.reduceMotion = reduceMotion
        state.player = player
        #if os(iOS)
        state.hideThreshold = CGFloat(settings.appleMusicLyricsScrollHideThreshold)
        state.isInterfaceHidden = isInterfaceHidden
        state.onInterfaceVisibilityChange = onInterfaceVisibilityChange
        state.onShareLyric = onShareLyric
        let wantsUserScroll = onInterfaceVisibilityChange != nil
        if wantsUserScroll != state.hasUserScrollHandler {
            state.hasUserScrollHandler = wantsUserScroll
            view.onUserScroll = wantsUserScroll ? { [weak state] event in
                guard let state, let onVisibilityChange = state.onInterfaceVisibilityChange else { return }
                switch event.phase {
                case .began:
                    state.scrollTracker.begin(isInterfaceVisible: !state.isInterfaceHidden)
                case .changed:
                    if let shows = state.scrollTracker.update(
                        offsetDelta: CGFloat(event.delta),
                        hideThreshold: state.hideThreshold
                    ) {
                        onVisibilityChange(shows)
                    }
                case .ended:
                    state.scrollTracker.end()
                }
            } : nil
        }
        let wantsLongPress = settings.lyricsLongPressToShare && onShareLyric != nil
        if wantsLongPress != state.hasLongPressHandler {
            state.hasLongPressHandler = wantsLongPress
            view.onLongPress = wantsLongPress ? { [weak state] event in
                guard let state, state.lines.indices.contains(event.groupIndex) else { return }
                let line = state.lines[event.groupIndex]
                guard line.text.count <= LyricsSelectionManager.defaultCharacterLimit else { return }
                state.onShareLyric?(line)
            } : nil
        }
        #endif
        let wantsSeek = settings.lyricsTapToSeek
        if wantsSeek != state.hasSeekHandler {
            state.hasSeekHandler = wantsSeek
            view.onSeek = wantsSeek ? { [weak view, weak state] target in
                guard let state, let player = state.player else { return }
                // Capture playing intent before `player.seek(to:)` transitions the
                // engine into `.loading` (which transiently flips `isPlaying` false).
                let wasPlaying = player.isPlaying || player.isLoading
                player.seek(to: target)
                state.lyricTapRevision = player.seekRevision
                state.seekRevision = player.seekRevision
                let targetTime = max(0, target + state.advance)
                if let view {
                    _ = view.synchronize(
                        time: targetTime,
                        playing: wasPlaying,
                        seek: true,
                        motion: state.reduceMotion ? .immediate : .cascade
                    )
                    if !wasPlaying && !view.bounds.isEmpty {
                        view.render(at: CACurrentMediaTime())
                    }
                }
            } : nil
        }
        let time = max(0, player.estimatedProgress() + advance)
        // Keep the lyric surface in playing presentation during the brief
        // `.loading` seek buffer after tapping a lyric so rows do not briefly
        // unscale/expand and snap back.
        let playing = player.isPlaying || (player.isLoading && state.lyricTapRevision == player.seekRevision)
        let duration = Double(player.currentSong?.durationMS ?? 0) / 1000
        #if os(iOS)
        let policy = settings.lyricsInterlude.detectionPolicy
        let policyChanged = state.interludePolicy != policy
        state.interludePolicy = policy
        #else
        let policyChanged = state.countdownEnabled != settings.lyricsInterludeCountdownEnabled
        state.countdownEnabled = settings.lyricsInterludeCountdownEnabled
        #endif
        if changed || policyChanged || state.duration != duration {
            state.lines = lines
            state.duration = duration
            #if os(iOS)
            let gaps = policy.map { LyricInterludeTimeline.interludes(in: lines, detectionPolicy: $0) } ?? []
            #else
            let gaps = state.countdownEnabled ? LyricInterludeTimeline.interludes(in: lines) : []
            #endif
            let document = LyricsDocument(lines: lines, duration: duration, interludes: gaps)
            view.install(document: document, time: time, playing: playing)
            if !playing && !view.bounds.isEmpty {
                _ = view.synchronize(time: time, playing: false, seek: true, motion: .immediate)
                view.render(at: CACurrentMediaTime())
            }
        } else {
            let seek = becameVisible || state.seekRevision != player.seekRevision
            let lyricTap = !becameVisible && seek && state.lyricTapRevision == player.seekRevision
            _ = view.synchronize(time: time, playing: playing, seek: seek, motion: lyricTap && !reduceMotion ? .cascade : .immediate)
            if seek && !playing && !view.bounds.isEmpty {
                view.render(at: CACurrentMediaTime())
            }
        }
        state.seekRevision = player.seekRevision
    }
}

#if os(iOS)
extension MelismaLyricsSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> LyricsView { LyricsView(frame: .zero) }
    func updateUIView(_ view: LyricsView, context: Context) { update(view, state: context.coordinator) }
    static func dismantleUIView(_ view: LyricsView, coordinator: Coordinator) { view.releaseRenderingResources() }
}
#else
extension MelismaLyricsSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> LyricsView { LyricsView(frame: .zero) }
    func updateNSView(_ view: LyricsView, context: Context) { update(view, state: context.coordinator) }
    static func dismantleNSView(_ view: LyricsView, coordinator: Coordinator) { view.releaseRenderingResources() }
}
#endif
