import SwiftUI

struct NowPlayingArtworkPage: View {
    static let pausedArtworkScale = NowPlayingPortraitLayout.pausedScale

    let song: Song

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            NowPlayingTrackInfo(song: song, compact: false)
                .frame(height: NowPlayingPortraitLayout.titleHeight)
        }
        .padding(.bottom, NowPlayingBottomControls.coreHeight + NowPlayingPortraitLayout.titleGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
