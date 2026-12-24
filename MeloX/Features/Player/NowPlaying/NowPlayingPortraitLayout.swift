import CoreGraphics
import Foundation

/// Portrait measurements in points, based on the 393 × 852 iOS 27.2 player.
/// The controls share the same baseline in artwork, lyrics and queue modes.
nonisolated enum NowPlayingPortraitLayout {
    static let margin: CGFloat = 32
    static let titleHeight: CGFloat = 50
    static let titleGap: CGFloat = 17
    static let pausedScale: CGFloat = 0.74
    static let progressHeight: CGFloat = 52
    static let transportHeight: CGFloat = 82
    static let volumeHeight: CGFloat = 44
    static let selectorHeight: CGFloat = 50
    static let beforeTransport: CGFloat = 12
    static let beforeVolume: CGFloat = 24
    static let beforeSelector: CGFloat = 4.5
    static let coreHeight: CGFloat = progressHeight + beforeTransport + transportHeight
        + beforeVolume + volumeHeight + beforeSelector + selectorHeight

    static func bottomPadding(safeArea: CGFloat, availableHeight: CGFloat) -> CGFloat {
        // Give the artwork more room on short screens without entering the safe area.
        let inset: CGFloat = min(53, max(12, availableHeight - 650))
        return max(0, inset - safeArea)
    }

    /// Size includes both horizontal margins, and excludes the grabber and bottom inset.
    static func cover(in size: CGSize, expanded: Bool) -> CGRect {
        let available: CGFloat = max(0, size.height - coreHeight - titleHeight - titleGap)
        let top: CGFloat = min(14, available / 8)
        let edge: CGFloat = max(0, min(size.width - 2 * margin, available - top - 14))
        let side: CGFloat = expanded ? edge : edge * pausedScale
        let left: CGFloat = (size.width - side) * 0.5
        let originY: CGFloat = top + (edge - side) * 0.5
        return CGRect(x: left, y: originY, width: side, height: side)
    }
}
