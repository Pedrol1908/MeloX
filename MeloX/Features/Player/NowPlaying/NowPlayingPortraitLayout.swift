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
    static let coreHeight = progressHeight + beforeTransport + transportHeight
        + beforeVolume + volumeHeight + beforeSelector + selectorHeight

    static func bottomPadding(safeArea: CGFloat, availableHeight: CGFloat) -> CGFloat {
        // Give the artwork more room on short screens without entering the safe area.
        let inset = min(53, max(12, availableHeight - 650))
        return max(0, inset - safeArea)
    }

    /// Size includes both horizontal margins, and excludes the grabber and bottom inset.
    static func cover(in size: CGSize, expanded: Bool) -> CGRect {
        let available = max(0, size.height - coreHeight - titleHeight - titleGap)
        let top = min(14, available / 8)
        let edge = max(0, min(size.width - 2 * margin, available - top - 14))
        let side = expanded ? edge : edge * pausedScale
        return CGRect(x: (size.width - side) / 2, y: top + (edge - side) / 2,
                      width: side, height: side)
    }
}
