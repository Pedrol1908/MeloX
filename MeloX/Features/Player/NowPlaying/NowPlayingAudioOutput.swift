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
        output = Self.presentation(for: outputs.map { ($0.portType, $0.portName) })
    }

    static func presentation(for outputs: [(AVAudioSession.Port, String)]) -> Output? {
        var names: [String] = []
        var firstPort: AVAudioSession.Port?
        for (type, portName) in outputs {
            guard type != .builtInSpeaker, type != .builtInReceiver else { continue }
            let name = portName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !names.contains(name) else { continue }
            if firstPort == nil { firstPort = type }
            names.append(name)
        }
        guard let firstPort else { return nil }
        let symbol = names.count == 1 ? deviceSymbol(for: firstPort, name: names[0]) : nil
        return Output(name: names.joined(separator: " · "), symbol: symbol)
    }

    // The public audio route provides a port type and user-editable name, not a model ID.
    // Preserve the original name above and only normalize it for symbol selection.
    private static func deviceSymbol(for port: AVAudioSession.Port, name: String) -> String? {
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        let symbol: String
        if key.contains("airpodspro") {
            symbol = "airpodspro"
        } else if key.contains("airpodsmax") {
            symbol = "airpodsmax"
        } else if key.contains("airpods") {
            symbol = "airpods"
        } else if key.contains("homepodmini") {
            symbol = "homepodmini"
        } else if key.contains("homepod") {
            symbol = "homepod"
        } else if key.contains("appletv") {
            symbol = "appletv"
        } else if port == .carAudio || key.contains("carplay") {
            symbol = "car.fill"
        } else if key.contains("speaker") || key.contains("音箱") || key.contains("音响") {
            symbol = "hifispeaker"
        } else {
            switch port {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                symbol = "headphones"
            case .usbAudio:
                symbol = "cable.connector"
            default:
                return nil
            }
        }
        // Never hide the system glyph when an SF Symbol is unavailable.
        return UIImage(systemName: symbol) == nil ? nil : symbol
    }
}
