import SwiftUI

// Keep the keyed lifecycle synchronous. Optimized builds have crashed in
// swift_task_dealloc when a generic task awaited a stored async (Key) closure.
// Let each concrete caller create its own task; this modifier only cancels it.
extension View {
    func libraryLoad<Key: Equatable>(
        id: Key?,
        launch: @escaping @MainActor (Key) -> Task<Void, Never>
    ) -> some View {
        modifier(LibraryLoad(key: id, launch: launch))
    }
}

private struct LibraryLoad<Key: Equatable>: ViewModifier {
    let key: Key?
    let launch: @MainActor (Key) -> Task<Void, Never>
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
        pending = launch(key)
    }

    private func cancel() {
        pending?.cancel()
        pending = nil
    }
}
