import AVFoundation
import Combine
import SwiftUI

/// Display the active output, not devices that are merely paired or available.
struct NowPlayingAudioOutput: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerStore.self) private var player
    @State private var name: String?

    var body: some View {
        ZStack {
            AudioRoutePicker()
                .frame(width: 44, height: 44)
                .offset(y: name == nil ? 0 : -6)
            if let name {
                Text(verbatim: name)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.middle)
                    .offset(y: 16)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .onAppear { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .onChange(of: player.isPlaying) { _, playing in
            if playing { refresh() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
                .receive(on: RunLoop.main)
        ) { _ in refresh() }
    }

    private func refresh() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        name = Self.displayName(for: outputs.map { ($0.portType, $0.portName) })
    }

    static func displayName(for outputs: [(AVAudioSession.Port, String)]) -> String? {
        var names: [String] = []
        for (type, portName) in outputs {
            guard type != .builtInSpeaker, type != .builtInReceiver else { continue }
            let name = portName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }
}
