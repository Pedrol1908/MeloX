import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Display the active output, not devices that are merely paired or available.
struct NowPlayingAudioOutput: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerStore.self) private var player
    @State private var output: Output?
    @State private var reader = HeadphoneModelReader()

    struct Output: Equatable {
        let name: String
        let symbol: String?
    }

    var body: some View {
        ZStack {
            AudioRoutePicker(usesDeviceIcon: output?.symbol != nil)
                .frame(width: 44, height: 44)
                .scaleEffect(output == nil ? 1.14 : 1)
                .opacity(output == nil ? 0.7 : 1)
                .overlay {
                    if let symbol = output?.symbol {
                        Group {
                            if symbol == AudioOutputPort.pro3Symbol {
                                AirPodsPro3Icon()
                                    .frame(width: 26, height: 19)
                            } else {
                                Image(systemName: symbol)
                                    .font(.system(size: 20, weight: .medium))
                                    .symbolRenderingMode(.monochrome)
                                    .foregroundStyle(.white.opacity(0.74))
                            }
                        }
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    }
                }
                .offset(y: output == nil ? 0 : -6)
            if let output {
                Text(verbatim: output.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.74))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.middle)
                    .offset(y: 23)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .onAppear { refresh() }
        .onDisappear { reader.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
            if phase == .background { reader.cancel() }
        }
        .onChange(of: player.isPlaying) { _, playing in
            if playing { refresh() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
                .merge(with: NotificationCenter.default.publisher(for: AudioOutputPort.iconChoiceChanged))
                .receive(on: RunLoop.main)
        ) { _ in refresh() }
    }

    private func refresh() {
        let outputs = AudioOutputPort.current
        output = Self.presentation(for: outputs)
        guard outputs.count == 1, let port = outputs.first, port.isBluetooth else {
            reader.cancel()
            return
        }
        guard scenePhase == .active, !port.usesPro3Fallback() else {
            reader.cancel()
            return
        }
        reader.identify(port) { [display = $output] _ in
            display.wrappedValue = Self.presentation(for: AudioOutputPort.current)
        }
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
        let symbol: String?
        if outputs.count == 1 {
            symbol = first.deviceSymbol()
        } else if names.count == 1, outputs.allSatisfy(\.isBluetooth) {
            // A headset can expose multiple profiles. Matching display names
            // alone never justify borrowing one port's saved model.
            symbol = "headphones"
        } else {
            symbol = nil
        }
        return Output(name: names.joined(separator: " · "), symbol: symbol)
    }
}

private struct AirPodsPro3Icon: View {
    private static let shell = Color.white.opacity(0.72)
    private static let tip = Color.white.opacity(0.42)

    var body: some View {
        if UIImage(systemName: AudioOutputPort.pro3Symbol) != nil {
            Image(systemName: AudioOutputPort.pro3Symbol)
                .resizable()
                .symbolRenderingMode(.palette)
                .scaledToFit()
                .foregroundStyle(Self.shell, Self.tip)
        } else {
            // Use the outward-facing ear tips even on OS versions without the Gen 3 symbol.
            Canvas { context, size in
                context.scaleBy(x: size.width / 78, y: size.height / 56)
                for right in [false, true] {
                    var ear = context
                    if right {
                        ear.translateBy(x: 78, y: 0)
                        ear.scaleBy(x: -1, y: 1)
                    }
                    var shell = Path()
                    shell.move(to: CGPoint(x: 10, y: 6))
                    shell.addCurve(to: CGPoint(x: 36, y: 8),
                                   control1: CGPoint(x: 19, y: -2), control2: CGPoint(x: 32, y: -3))
                    shell.addCurve(to: CGPoint(x: 24, y: 29),
                                   control1: CGPoint(x: 41, y: 18), control2: CGPoint(x: 32, y: 26))
                    shell.addCurve(to: CGPoint(x: 10, y: 6),
                                   control1: CGPoint(x: 29, y: 19), control2: CGPoint(x: 20, y: 6))
                    shell.closeSubpath()
                    shell.addEllipse(in: CGRect(x: 24, y: 6, width: 5, height: 5))
                    shell.move(to: CGPoint(x: 14, y: 34))
                    shell.addLine(to: CGPoint(x: 27, y: 30))
                    shell.addLine(to: CGPoint(x: 27, y: 52))
                    shell.addQuadCurve(to: CGPoint(x: 23, y: 56), control: CGPoint(x: 27, y: 56))
                    shell.addLine(to: CGPoint(x: 18, y: 56))
                    shell.addQuadCurve(to: CGPoint(x: 14, y: 52), control: CGPoint(x: 14, y: 56))
                    shell.closeSubpath()
                    ear.fill(shell, with: .color(Self.shell), style: FillStyle(eoFill: true))

                    ear.translateBy(x: 10.5, y: 21.5)
                    ear.rotate(by: .degrees(-38))
                    var tip = Path(ellipseIn: CGRect(x: -9, y: -12.5, width: 18, height: 25))
                    tip.addEllipse(in: CGRect(x: -5, y: -4, width: 5, height: 8))
                    ear.fill(tip, with: .color(Self.tip), style: FillStyle(eoFill: true))
                }
            }
        }
    }
}
