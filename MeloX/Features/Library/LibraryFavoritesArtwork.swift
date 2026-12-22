import SwiftUI

/// The NetEase liked-songs playlist has no user-editable cover.
struct LibraryFavoritesArtwork: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let shape = RoundedRectangle(cornerRadius: side * 0.075, style: .continuous)
            shape
                .fill(colorScheme == .dark ? Color(uiColor: .systemGray5) : Color(white: 0.93))
                .overlay {
                    Image(systemName: "star.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Color(red: 1, green: 0.15, blue: 0.28))
                        .frame(width: side * 0.54, height: side * 0.54)
                }
                .overlay { shape.strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
