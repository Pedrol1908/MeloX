import SwiftUI

// Keep library work outside SwiftUI's task continuation. The iOS 27.3 crash
// occurred while that continuation was releasing its async context.
extension View {
    func libraryLoad<Key: Equatable>(
        id: Key?,
        perform: @escaping @MainActor (Key) async -> Void
    ) -> some View {
        modifier(LibraryLoad(key: id, perform: perform))
    }
}

private struct LibraryLoad<Key: Equatable>: ViewModifier {
    let key: Key?
    let perform: @MainActor (Key) async -> Void
    @State private var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear { start(key) }
            .onChange(of: key) { _, key in start(key) }
            .onDisappear { cancel() }
    }

    private func start(_ key: Key?) {
        cancel()
        guard let key else { return }
        pending = Task { @MainActor [perform] in
            guard !Task.isCancelled else { return }
            await perform(key)
        }
    }

    private func cancel() {
        pending?.cancel()
        pending = nil
    }
}
