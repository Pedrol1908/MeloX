import AVFoundation
import Combine
import SwiftUI

struct PlayerAppearanceSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle("ui.settings.player_appearance.melisma", isOn: $settings.usesMelismaPresentation)
                Picker(
                    "ui.settings.player_appearance.background_style",
                    selection: $settings.backgroundSelection
                ) {
                    ForEach(PlayerBackgroundStyle.allCases) { style in
                        Text(style.title).tag(Optional(style))
                    }
                    Text(verbatim: "MelismaKit").tag(PlayerBackgroundStyle?.none)
                }

                valueSlider(
                    title: L10n.string("ui.settings.player_appearance.saturation"),
                    value: $settings.playerBackgroundSaturation,
                    range: 0.4...1.2,
                    step: 0.05,
                    valueText:
                        L10n.percent(settings.playerBackgroundSaturation)
                )

                if settings.backgroundSelection != .blurredArtwork {
                    Picker(
                        "ui.settings.player_appearance.render_quality",
                        selection: $settings.playerBackgroundRenderQuality
                    ) {
                        ForEach(PlayerBackgroundRenderQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }

                    Text(settings.playerBackgroundRenderQuality.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    valueSlider(
                        title: L10n.string("ui.settings.player_appearance.motion_speed"),
                        value:
                            $settings
                                .playerBackgroundMotionIntensity,
                        range: 0.4...1.4,
                        step: 0.1,
                        valueText:
                            L10n.percent(settings.playerBackgroundMotionIntensity)
                    )

                    if settings.backgroundSelection == .flowingLight {
                        Toggle(
                            "ui.settings.player_appearance.beat_vignette",
                            isOn:
                                $settings
                                    .playerBackgroundBeatEffectsEnabled
                        )
                    } else {
                        Toggle(
                            "ui.settings.player_appearance.audio_response",
                            isOn:
                                $settings
                                    .playerBackgroundAudioResponseEnabled
                        )
                    }
                } else {
                    valueSlider(
                        title: L10n.string("ui.settings.player_appearance.blur"),
                        value: $settings.playerBackgroundBlur,
                        range: 0...140,
                        step: 5,
                        valueText:
                            L10n.integer(Int(settings.playerBackgroundBlur))
                    )
                }

                Toggle(
                    "ui.settings.player_appearance.shrink_paused_artwork",
                    isOn: $settings.shrinksPausedArtwork
                )
            } header: {
                Text("ui.settings.player_appearance.background.section")
            } footer: {
                Text(backgroundFooter)
            }

            HeadphoneIconSettings()

            Section {
                Toggle(
                    "ui.settings.player_appearance.atmos_badge",
                    isOn: $settings.decorativeAtmosBadge
                )
            } footer: {
                Text("ui.settings.player_appearance.atmos_badge.detail")
            }

            Section {
                Picker(
                    "ui.settings.player_appearance.screen_awake",
                    selection: $settings.playerScreenAwakeMode
                ) {
                    ForEach(PlayerScreenAwakeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("ui.settings.player_appearance.screen.section")
            } footer: {
                Text("ui.settings.player_appearance.screen.footer")
            }
        }
        .navigationTitle("ui.settings.catalog.player_appearance.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var backgroundFooter: String {
        switch settings.backgroundSelection {
        case nil:
            L10n.string("ui.settings.player_appearance.melisma.detail")
        case .appleMusicBackdrop:
            L10n.string("ui.settings.player_appearance.background.apple_music.footer")
        case .flowingLight:
            L10n.string("ui.settings.player_appearance.background.flowing_light.footer")
        case .blurredArtwork:
            L10n.string("ui.settings.player_appearance.background.blurred_artwork.footer")
        }
    }

    private func valueSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        valueText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: valueText)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
    }
}

private struct HeadphoneIconSettings: View {
    @Environment(\.scenePhase) private var phase
    @State private var port: AudioOutputPort?
    @State private var pro3 = false

    var body: some View {
        Section {
            if let port {
                LabeledContent("ui.settings.output.current") {
                    Text(verbatim: port.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Picker("ui.settings.output.icon", selection: Binding(
                    get: { pro3 },
                    set: { value in
                        port.setPro3Fallback(value)
                        refresh()
                    }
                )) {
                    Text("ui.settings.output.auto").tag(false)
                    Text(verbatim: "AirPods Pro 3").tag(true)
                }
                .id(port.uid)
            } else {
                Text("ui.settings.output.connect")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("ui.settings.output.headphones")
        } footer: {
            if port != nil {
                Text("ui.settings.output.local")
            }
        }
        .onAppear { refresh() }
        .onChange(of: phase) { _, new in if new == .active { refresh() } }
        .onReceive(
            NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .merge(with: NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
                .merge(with: NotificationCenter.default.publisher(for: AudioOutputPort.iconChoiceChanged))
                .receive(on: RunLoop.main)
        ) { _ in refresh() }
    }

    private func refresh() {
        let current = AudioOutputPort.configurablePort(in: AudioOutputPort.current)
        port = current
        pro3 = current?.usesPro3Fallback() == true
    }
}
