import SwiftUI

enum NowPlayingInterfaceTransition {
    typealias ControlLayer = NowPlayingInterfaceLayer

    private static let motion = NowPlayingMotionSpec.appleMusic26.interface

    static func interfaceAnimation(
        isVisible: Bool,
        reducesMotion: Bool
    ) -> Animation? {
        guard !reducesMotion else { return nil }
        return isVisible
            ? motion.coreShow.animation
            : motion.coreHide.animation
    }

    static func hiddenOffset(
        for layer: ControlLayer
    ) -> CGFloat {
        motion.hiddenOffset(for: layer)
    }

    static func controlAnimation(
        isVisible: Bool,
        reducesMotion: Bool,
        opacity: Bool = false
    ) -> Animation? {
        guard !reducesMotion else { return nil }
        if isVisible { return motion.controlsShow.animation }
        return opacity ? motion.controlsFadeOut.animation : motion.controlsHide.animation
    }

    static func languageAnimation(isVisible: Bool, reducesMotion: Bool) -> Animation? {
        guard !reducesMotion else { return nil }
        return isVisible ? motion.languageShow.animation : motion.languageHide.animation
    }
}
