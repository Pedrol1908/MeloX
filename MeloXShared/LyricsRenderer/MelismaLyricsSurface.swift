import SwiftUI
import MelismaKit
import MelismaModel
#if os(iOS)
import MelismaBackground
import MelismaStage
#endif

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
    var visibleCanvasRect: CGRect? = nil
    var isInterfaceHidden = false
    var onInterfaceVisibilityChange: ((Bool) -> Void)? = nil
    var onShareLyric: ((LyricLine) -> Void)? = nil

    #if os(iOS)
    @Environment(PlaybackScrub.self) private var playbackScrub: PlaybackScrub?

    struct Stage {
        let configuration: MelismaStageConfiguration
        let artwork: CGImage?
        let reactive: Bool
        let foreground: Bool
        let visibleRatio: Double
    }
    var stage: Stage? = nil
    #endif

    final class Coordinator {
        var lines: [LyricLine] = []
        var hasWordTiming = false
        var estimatesMissing = false
        var showsAuthored = true
        var duration: TimeInterval = 0
        #if os(iOS)
        var interludePolicy: LyricInterludeDetectionPolicy?
        #else
        var countdownEnabled = true
        #endif
        var lastPreviewTime: TimeInterval?
        var seekRevision: Int?
        var lyricTapRevision: Int?
        var advance: Double = 0
        var reduceMotion = false
        var player: PlayerStore?
        var hasSeekHandler = false
        #if os(iOS)
        var scrollTracker = LyricsScrollInterfaceVisibilityTracker()
        var isInterfaceHidden = false
        var lastPlaying: Bool?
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

    private static func melismaFontWeight(for weight: LyricsFontWeight) -> MelismaKit.LyricsFontWeight {
        switch weight {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        }
    }

    #if os(iOS)
    /// Preserve MelismaKit's own scale and solver unless the listener opts in.
    @MainActor static func configureSpring(
        for view: LyricsView, configuration: inout LyricsConfiguration,
        settings: AppSettings, reduceMotion: Bool
    ) {
        #if MEOWX_LYRIC_SPRING
        if settings.melismaWordLiftEnabled && !reduceMotion {
            configuration.meowXWordLiftHeight = settings.melismaWordLiftHeight
            configuration.meowXWordLiftSpeed = settings.melismaWordLiftSpeed
        }
        let custom = settings.melismaSpringEnabled && !reduceMotion
        guard custom else {
            view.meowXScaleSpring = nil
            return
        }
        configuration.effects.inactiveRowScale = 1 - settings.melismaSpringAmount
        let speed = settings.melismaSpringSpeed
        // Scale time while preserving the same damping ratio and peak height.
        view.meowXScaleSpring = SpringParameters(
            mass: 1, damping: 16 * speed, stiffness: 380 * speed * speed
        )
        #endif
    }
    #endif

    @MainActor private func update(_ view: LyricsView, state: Coordinator) {
        // Visibility is persisted by AppSettings. The library's built-in
        // context menu would only toggle it until the next clock update.
        if view.showsRowVisibilityMenuItems { view.showsRowVisibilityMenuItems = false }
        let becameVisible = active && !view.automaticDisplayUpdates
        if active != view.automaticDisplayUpdates { view.automaticDisplayUpdates = active }
        guard active else { return }

        #if os(iOS)
        let preview = playbackScrub?.previewPosition(for: player)
        #else
        let preview: TimeInterval? = nil
        #endif
        let color = foreground.resolve(in: environment)
        func ink(_ alpha: Double) -> LyricsColor {
            LyricsColor(Double(color.red), Double(color.green), Double(color.blue), alpha: alpha * Double(color.opacity))
        }
        var config = LyricsConfiguration()
        let profile = settings.appleMusicLyricsMotionProfile
        config.typography.fontWeight = Self.melismaFontWeight(for: profile == nil ? settings.lyricsFontWeight : .heavy)
        // MeowX places the focus relative to the lyric viewport. Melisma 1.x
        // otherwise shifts that position up another 64 points.
        config.layout.focusOffset = 0
        config.motion.focusesInterludeSlot = true
        config.motion.compactsInterludeSlot = true
        config.behavior.timing.preservesCompletedParallelHighlight = false
        config.behavior.timing.highlightAnticipation = reduceMotion ? 0 : 0.12
        #if os(iOS)
        let typography = settings.appleMusicLyricsTypographyProfile
        let fontSize = settings.effectiveAppleMusicLyricsPrimaryFontSize
        config.typography.secondaryFontSize = typography?.translationFontSize
            ?? (fontSize * settings.lyricsTranslationFontScale)
        config.typography.secondaryFontWeight = typography == nil ? .medium : .heavy
        let translationOpacity = typography == nil ? settings.lyricsTranslationOpacity : 0.48
        // The playback clock already includes the user's lyric advance.
        config.behavior.timing.isLeadInEnabled = false
        config.behavior.timing.bridgeShortGap = 1.8
        config.behavior.interaction.showsTapHighlight = true
        config.layout.horizontalPadding = horizontalPadding
        config.layout.lineWrapping = .automatic
        config.layout.interludeDotScale = profile == nil ? 2.25 : 1.95
        config.layout.focusAnchor = .top
        config.layout.focusPosition = profile != nil && horizontalPadding == 32 ? 0.06 : 0.075
        if profile != nil {
            config.effects.wordFadeWidth = 0.36
            config.behavior.timing.highlightAnticipation = reduceMotion ? 0 : 0.075
        }
        config.motion.springDuration = 0.50
        config.motion.springBounce = 0.34
        // Match sub-line movement to MelismaKit's 0.28 s content fade
        // without changing the spring used for normal lyric progression.
        config.motion.resizeSpring = SpringParameters(mass: 1, damping: 34, stiffness: 289, isSoft: true)
        Self.configureSpring(for: view, configuration: &config, settings: settings, reduceMotion: reduceMotion)
        config.appearance.contentOpacity = 0.88
        config.appearance.inactiveRowOpacity = profile == nil ? 0.90 : 0.80
        config.effects.blurTransition = 0.40
        // The stand-alone surface is masked by SwiftUI. On the shared
        // canvas only the lyric pass should fade at the controls.
        if let stage {
            let fraction = max(0.45, stage.visibleRatio)
            config.layout.focusPosition = (config.layout.focusPosition ?? 0.06) / fraction
            config.effects.topEdgeFadeFraction = 0.06 / fraction
            config.effects.bottomEdgeFadeFraction = isInterfaceHidden ? 0.08 : 0.16
        } else {
            config.effects.topEdgeFadeFraction = 0
            config.effects.bottomEdgeFadeFraction = 0
        }
        if view.visibleCanvasRect != visibleCanvasRect { view.visibleCanvasRect = visibleCanvasRect }
        #else
        let fontSize = settings.lyricsFontSize
        config.typography.cjkFontFamily = "PingFang SC"
        config.typography.secondaryFontWeight = .medium
        config.typography.secondaryFontSize = fontSize * (profile == nil ? settings.lyricsTranslationFontScale : 0.60)
        let translationOpacity = profile == nil ? settings.lyricsTranslationOpacity : 0.42
        config.layout.focusAnchor = .center
        config.layout.focusPosition = 0.35
        config.layout.interludeDotScale = 1.95
        config.effects.blurTransition = profile?.focusBlurTransitionDuration ?? 0.12
        #endif
        config.typography.fontSize = fontSize
        config.content.showsTranslation = settings.lyricsTranslationEnabled
        config.content.showsRomanization = settings.lyricsRomanizationEnabled
        #if os(iOS)
        let estimateMissing = settings.lyricsPseudoWordByWord
        #else
        let estimateMissing = false
        #endif
        // When only estimates are enabled, keep existing word-timed rows
        // line-synchronized and estimate only rows without authored timing.
        let showAuthored = !estimateMissing || settings.lyricsWordByWord
        let timingChanged = state.estimatesMissing != estimateMissing || state.showsAuthored != showAuthored
        config.effects.forcesLineTiming = !settings.lyricsWordByWord && !estimateMissing
        config.motion.isSpringEnabled = !reduceMotion
        config.effects.isInactiveRowScaleEnabled = !reduceMotion
        config.effects.isEmphasisEnabled = !reduceMotion
        config.effects.blurRadius = profile?.nonFocusedBlurRadius ?? settings.lyricsBlurIntensity
        config.effects.maxBlurRadius = profile?.maximumNonFocusedBlurRadius ?? (2 * settings.lyricsBlurIntensity)
        config.effects.isBlurEnabled = preview == nil && allowsBlur && !reduceMotion && config.effects.blurRadius > 0
        config.effects.isGlowEnabled = settings.lyricsGlowEnabled && !reduceMotion

        var palette = LyricsPalette.dark
        palette.mainActive = ink(1)
        palette.mainInactive = ink(0.34)
        palette.lineTimingInactive = palette.mainInactive
        palette.secondary = ink(translationOpacity)
        palette.lineTimingSecondary = palette.secondary
        palette.backgroundActive = ink(0.86)
        palette.backgroundInactive = ink(0.55)
        palette.backgroundKaraoke = ink(0.9)
        config.appearance.palette = palette
        #if os(iOS)
        let annotationsChanged = view.configuration.content.showsTranslation != config.content.showsTranslation
            || view.configuration.content.showsRomanization != config.content.showsRomanization
        let previousAdvance = state.advance
        #endif
        if view.configuration != config { view.configuration = config }
        // The renderer interpolates between the player's published clock samples.
        if preview == nil { _ = player.progress }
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
                // Display groups can be reordered during timing repair.
                guard let state, let id = event.sourceID, let index = Int(id),
                      state.lines.indices.contains(index) else { return }
                let line = state.lines[index]
                guard line.text.count <= LyricsSelectionManager.defaultCharacterLimit else { return }
                state.onShareLyric?(line)
            } : nil
        }
        #endif
        let wantsSeek = settings.lyricsTapToSeek
        if wantsSeek != state.hasSeekHandler {
            state.hasSeekHandler = wantsSeek
            view.onLineTap = wantsSeek ? { [weak view, weak state] event in
                guard let state, let player = state.player else { return }
                let target = event.seekTime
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
        // Freeze only the lyric clock under the finger. The audio engine keeps
        // its existing intent until PlaybackScrub commits a single seek.
        let time = max(0, (preview ?? player.estimatedProgress()) + advance)
        let leavingPreview = state.lastPreviewTime != nil && preview == nil
        // Keep the lyric surface in playing presentation during the brief
        // `.loading` seek buffer after tapping a lyric so rows do not briefly
        // unscale/expand and snap back.
        let playing = preview == nil && (
            player.isPlaying || (player.isLoading && state.lyricTapRevision == player.seekRevision)
        )
        let duration = player.duration.isFinite && player.duration > 0
            ? player.duration : Double(player.currentSong?.durationMS ?? 0) / 1000
        #if os(iOS)
        let playingChanged = state.lastPlaying != playing
        state.lastPlaying = playing
        let policy = settings.lyricsInterlude.detectionPolicy
        let policyChanged = state.interludePolicy != policy
        state.interludePolicy = policy
        #else
        let policyChanged = state.countdownEnabled != settings.lyricsInterludeCountdownEnabled
        state.countdownEnabled = settings.lyricsInterludeCountdownEnabled
        #endif
        if changed || policyChanged || timingChanged {
            state.estimatesMissing = estimateMissing
            state.showsAuthored = showAuthored
            state.lines = lines
            state.duration = duration
            #if os(iOS)
            let gaps = policy.map { LyricInterludeTimeline.interludes(in: lines, detectionPolicy: $0) } ?? []
            #else
            let gaps = state.countdownEnabled ? LyricInterludeTimeline.interludes(in: lines) : []
            #endif
            let document = MelismaModel.LyricsDocument(
                lines: lines, duration: duration, interludes: gaps,
                estimateMissing: estimateMissing, showAuthored: showAuthored
            )
            view.install(document: document, time: time, playing: playing)
            if !playing && !view.bounds.isEmpty {
                _ = view.synchronize(time: time, playing: false, seek: true, motion: .immediate)
                view.render(at: CACurrentMediaTime())
            }
        } else {
            if state.duration != duration {
                state.duration = duration
                view.setMediaDuration(duration > 0 ? duration : nil)
            }
            if preview != nil {
                if becameVisible || state.lastPreviewTime != time {
                    _ = view.synchronize(time: time, playing: false, seek: true,
                                         motion: reduceMotion ? .immediate : .preview)
                }
            } else {
                // Cancellation does not increment seekRevision. Re-anchor even
                // when the finger moved only a fraction of a second.
                let seek = leavingPreview || becameVisible || state.seekRevision != player.seekRevision
                #if os(iOS)
                // The content toggle already wakes the renderer. Re-sampling
                // the player clock here can be treated as a seek after menu
                // tracking, cancelling reflow and jumping to a different row.
                if annotationsChanged && !seek && !playingChanged && previousAdvance == advance {
                    return
                }
                #endif
                let lyricTap = !leavingPreview && !becameVisible && seek && state.lyricTapRevision == player.seekRevision
                _ = view.synchronize(time: time, playing: playing, seek: seek,
                                     motion: lyricTap && !reduceMotion ? .cascade : .immediate)
                if seek && !playing && !view.bounds.isEmpty {
                    view.render(at: CACurrentMediaTime())
                }
            }
        }
        state.lastPreviewTime = preview == nil ? nil : time
        state.seekRevision = player.seekRevision
    }
}

#if os(iOS)
extension MelismaLyricsSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        if stage != nil { return MelismaStageView(frame: .zero) }
        let view = LyricsView(frame: .zero)
        view.defersSurfaceBlendToHost = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if let lyrics = view as? LyricsView {
            update(lyrics, state: context.coordinator)
            return
        }
        guard let host = view as? MelismaStageView, let stage else { return }
        let lyrics = host.lyricsView
        host.artwork = stage.artwork
        host.stageConfiguration = stage.configuration
        if stage.reactive {
            if host.audioEnergyProvider == nil {
                host.audioEnergyProvider = { [weak player] in
                    guard let bands = player?.currentAudioSpectrum.meter else { return .zero }
                    return BackdropAudioEnergy(
                        bass: bands.x, lowMid: (bands.x + bands.y) * 0.5,
                        midHigh: bands.y, presence: bands.z
                    )
                }
            }
        } else if host.audioEnergyProvider != nil {
            host.audioEnergyProvider = nil
            host.audioEnergy = .zero
        }
        host.isUserInteractionEnabled = active
        guard stage.foreground else {
            lyrics.automaticDisplayUpdates = false
            return
        }
        if active {
            update(lyrics, state: context.coordinator)
        } else {
            // A stage with no document drives only its backdrop. Leaving
            // lyrics installed here would draw them behind the cover/queue.
            if lyrics.document != nil {
                lyrics.clear()
                context.coordinator.lines = []
                context.coordinator.onShareLyric = nil
                context.coordinator.onInterfaceVisibilityChange = nil
            }
            lyrics.automaticDisplayUpdates = true
        }
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        if let host = view as? MelismaStageView {
            host.audioEnergyProvider = nil
            host.releaseRenderingResources()
        } else {
            (view as? LyricsView)?.releaseRenderingResources()
        }
    }
}
#else
extension MelismaLyricsSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> LyricsView { LyricsView(frame: .zero) }
    func updateNSView(_ view: LyricsView, context: Context) { update(view, state: context.coordinator) }
    static func dismantleNSView(_ view: LyricsView, coordinator: Coordinator) { view.releaseRenderingResources() }
}
#endif
