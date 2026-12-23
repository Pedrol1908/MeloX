import SwiftUI

/// The existing live artwork background supplies the colour below the cover.
struct PortraitRecordCover: View {
    let url: URL

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = min(proxy.size.height * 0.62, width * 1.24)
            ArtworkImage(url: url, cornerRadius: 0, aspectRatio: width / max(height, 1), showsProgress: false)
                .frame(width: width, height: height)
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.32), .clear, .clear, .black.opacity(0.38)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .mask {
                    LinearGradient(stops: [
                        .init(color: .white, location: 0.60),
                        .init(color: .white.opacity(0.68), location: 0.76),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
