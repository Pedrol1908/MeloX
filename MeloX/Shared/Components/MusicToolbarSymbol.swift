import SwiftUI

/// Give different SF Symbols the same centered canvas inside native toolbars.
struct MusicToolbarSymbol: View {
    let systemName: String

    var emphasizesCollectionAction = false

    var body: some View {
        Image(systemName: systemName)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: emphasizesCollectionAction ? 20 : 18,
                          weight: emphasizesCollectionAction ? .bold : .regular))
            .imageScale(.medium)
            .frame(width: 26, height: 26, alignment: .center)
            .accessibilityHidden(true)
    }
}
