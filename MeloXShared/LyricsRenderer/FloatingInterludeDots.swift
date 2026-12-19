import SwiftUI

/// Follow audio time so pausing, seeking and PiP frame snapshots all show
/// the same countdown, without starting a second animation clock.
struct FloatingInterludeDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let interlude: LyricInterlude
    let time: TimeInterval
    let diameter: CGFloat

    private var presentation: AppleMusicInterludeDotsPresentation {
        #if os(iOS)
        .make(playbackTime: time, interlude: interlude, reducesMotion: reduceMotion)
        #else
        .make(playbackTime: time, interlude: interlude, profile: .macOS26_6, reducesMotion: reduceMotion)
        #endif
    }

    var body: some View {
        let dots = presentation
        HStack(spacing: diameter * 0.65) {
            ForEach(dots.dotOpacities.indices, id: \.self) { index in
                Circle()
                    .frame(width: diameter, height: diameter)
                    .opacity(dots.dotOpacities[index])
            }
        }
        .scaleEffect(dots.scale)
        .opacity(dots.opacity)
        .accessibilityHidden(true)
    }
}
