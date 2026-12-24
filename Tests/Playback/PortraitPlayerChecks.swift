import CoreGraphics
import Foundation

@main
struct PortraitPlayerChecks {
    static func main() {
        typealias Layout = NowPlayingPortraitLayout
        for safeBottom: CGFloat in [21, 34] {
            let available: CGFloat = 852 - 59 - safeBottom
            let bottom: CGFloat = safeBottom + Layout.bottomPadding(safeArea: safeBottom, availableHeight: available)
            let height: CGFloat = 774 - bottom
            let size = CGSize(width: 393, height: height)
            let frame = Layout.cover(in: size, expanded: true)
            precondition(frame == CGRect(x: 32, y: 14, width: 329, height: 329))
            let paused = Layout.cover(in: size, expanded: false)
            precondition(abs(frame.midY - paused.midY) < 0.01 && frame.contains(paused))
            let core: CGFloat = 852 - bottom - Layout.coreHeight
            precondition(core - Layout.titleGap - Layout.titleHeight / 2 == 488.5)
            precondition(core + 18 == 548.5)
            let transport: CGFloat = core + Layout.progressHeight + Layout.beforeTransport
            precondition(transport + Layout.transportHeight / 2 == 635.5)
            let volume: CGFloat = transport + Layout.transportHeight + Layout.beforeVolume
            precondition(volume + Layout.volumeHeight / 2 == 722.5)
            precondition(852 - bottom - Layout.selectorHeight / 2 == 774)
        }
        for size in [CGSize(width: 375, height: 571), CGSize(width: 430, height: 801)] {
            let frame = Layout.cover(in: size, expanded: true)
            precondition(frame.minX >= Layout.margin && frame.width > 0 && frame.width == frame.height)
            precondition(frame.maxY < size.height - Layout.coreHeight - Layout.titleGap - Layout.titleHeight)
        }
        precondition(AppleMusicLyricsTypographyProfile.iOS27_2.primaryFontSize == 34)
        precondition(AppleMusicLyricsTypographyProfile.iOS27_2.translationFontSize == 20)
        for format: String? in [nil, "sky", "c51", "5.1", "eac3", "Dolby Digital Plus", "not-atmos"] {
            precondition(!PlaybackFormatLabel.isAtmos(format))
        }
        for format in ["Dolby Atmos", "E-AC-3 JOC", "ec-3-joc"] {
            precondition(PlaybackFormatLabel.isAtmos(format))
        }
        print("Portrait player, lyric preset and source format checks passed")
    }
}
