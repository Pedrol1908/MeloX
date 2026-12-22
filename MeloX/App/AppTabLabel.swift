import SwiftUI

extension AppTab {
    func navigationLabel(title: String) -> some View {
        Label {
            Text(title)
        } icon: {
            self == .library ? Image("LibraryTab") : Image(systemName: systemImage)
        }
    }
}
