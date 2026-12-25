import Combine
import MelismaBackground
import MelismaStage
import SwiftUI
import UIKit

struct MelismaViewport {
    let bounds: Anchor<CGRect>
    let padding: Double
    let bottomInset: CGFloat
}

struct MelismaViewportKey: PreferenceKey {
    static var defaultValue: MelismaViewport? { nil }
    static func reduce(value: inout MelismaViewport?, nextValue: () -> MelismaViewport?) {
        if let next = nextValue() { value = next }
    }
}

/// A single Metal canvas survives page changes. Only the lyric viewport
/// moves. The backdrop always spans the screen, including the safe areas.
struct NowPlayingMelismaStage: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDimFlashingLights) private var dimFlashingLights
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @State private var artwork: CGImage?
    @State private var share: LyricSharePresentation?
    @State private var observesSpectrum = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    let song: Song
    let lyrics: [LyricLine]
    let viewport: MelismaViewport?
    let isInterfaceHidden: Bool
    let onInterfaceVisibilityChange: (Bool) -> Void

    private var animate: Bool {
        phase == .active && player.isPlaying && !reduceMotion && !luminanceReduced
    }

    private var reactsToAudio: Bool {
        animate && !dimFlashingLights && settings.playerBackgroundAudioResponseEnabled
    }

    private var backdrop: BackdropConfiguration {
        var config = BackdropConfiguration.standard
        config.saturation *= Float(settings.playerBackgroundSaturation)
        config.flowSpeed = reduceMotion ? 0 : Float(settings.playerBackgroundMotionIntensity)
        if !reactsToAudio { config.audioReactivity = 0 }
        if reduceMotion { config.crossfadeDuration = 0 }
        return config
    }

    private var stride: Int {
        if lowPower || settings.playerBackgroundRenderQuality == .low { return 4 }
        return settings.playerBackgroundRenderQuality == .high ? 1 : 2
    }

    var body: some View {
        GeometryReader { proxy in
            let panel = viewport.map { proxy[$0.bounds] } ?? .zero
            let inset = min(panel.height * 0.55, viewport?.bottomInset ?? 0)
            let frame = CGRect(x: panel.minX, y: panel.minY, width: panel.width,
                               height: panel.height - inset)
            let visible = !frame.isEmpty && !lyrics.isEmpty
            MelismaLyricsSurface(
                lines: visible ? lyrics : [], player: player, settings: settings,
                active: visible, foreground: .white,
                horizontalPadding: viewport?.padding,
                isInterfaceHidden: isInterfaceHidden,
                onInterfaceVisibilityChange: onInterfaceVisibilityChange,
                onShareLyric: { line in
                    share = LyricSharePresentation(song: song, lyrics: lyrics, initialLyricID: line.id)
                },
                stage: .init(
                    configuration: MelismaStageConfiguration(
                        backdrop: backdrop, backdropFrameStride: stride, isPlaying: animate,
                        lyricsFrame: visible ? frame : nil
                    ),
                    artwork: artwork, reactive: reactsToAudio, foreground: phase == .active,
                    visibleRatio: visible ? Double(frame.height / max(1, panel.height)) : 1
                )
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
        }
        .task(id: song.album?.artworkURL) {
            guard let url = song.album?.artworkURL else { artwork = nil; return }
            let image = await AppleMusicBackdropArtworkCache.shared.rawImage(for: url)
            guard !Task.isCancelled else { return }
            artwork = image?.cgImage
        }
        .onChange(of: reactsToAudio, initial: true) { _, enabled in
            observeSpectrum(enabled)
        }
        .onDisappear { observeSpectrum(false) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .sheet(item: $share) { presentation in
            LyricsShareExperienceView(presentation: presentation)
                .presentationDetents([.large])
        }
    }

    private func observeSpectrum(_ enabled: Bool) {
        guard enabled != observesSpectrum else { return }
        observesSpectrum = enabled
        if enabled { player.beginAudioSpectrumObservation() }
        else { player.endAudioSpectrumObservation() }
    }
}
