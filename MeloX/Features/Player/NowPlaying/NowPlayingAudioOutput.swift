import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Display the active output, not devices that are merely paired or available.
struct NowPlayingAudioOutput: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerStore.self) private var player
    @State private var output: Output?

    struct Output: Equatable {
        let name: String
        let symbol: String?
    }

    var body: some View {
        ZStack {
            AudioRoutePicker(usesDeviceIcon: output?.symbol != nil)
                .frame(width: 44, height: 44)
                .overlay {
                    if let symbol = output?.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 20, weight: .medium))
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }
                .offset(y: output == nil ? 0 : -6)
            if let output {
                Text(verbatim: output.name)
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
        output = Self.presentation(for: outputs.map { AudioOutputPort($0) })
    }

    static func presentation(for outputs: [AudioOutputPort]) -> Output? {
        var names: [String] = []
        var first: AudioOutputPort?
        for port in outputs {
            guard port.type != .builtInSpeaker, port.type != .builtInReceiver,
                  !port.name.isEmpty, !names.contains(port.name) else { continue }
            if first == nil { first = port }
            names.append(port.name)
        }
        guard let first else { return nil }
        let symbol = names.count == 1 ? first.deviceSymbol() : nil
        return Output(name: names.joined(separator: " · "), symbol: symbol)
    }
}
