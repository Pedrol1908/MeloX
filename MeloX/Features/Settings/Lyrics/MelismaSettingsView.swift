import SwiftUI

struct MelismaSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle("ui.settings.player_appearance.melisma", isOn: $settings.usesMelismaPresentation)

                if !settings.usesMelismaPresentation {
                    Toggle("ui.settings.lyrics.appearance.renderer_only", isOn: $settings.usesMelismaRenderer)
                        .disabled(settings.lyricsStyle != .appleMusic)
                }
            } footer: {
                if settings.usesMelismaPresentation {
                    Text("ui.settings.player_appearance.melisma.detail")
                } else if settings.lyricsStyle == .appleMusic {
                    Text("ui.settings.lyrics.melisma.lyrics_only")
                } else {
                    Text("ui.settings.lyrics.melisma.requires_apple_music")
                }
            }

            #if MEOWX_LYRIC_SPRING
            Section {
                Toggle("ui.settings.lyrics.melisma.spring", isOn: $settings.melismaSpringEnabled)

                if settings.melismaSpringEnabled {
                    PlayerSettingSlider(
                        title: L10n.string("ui.settings.lyrics.melisma.amount"),
                        value: $settings.melismaSpringAmount,
                        range: AppSettings.melismaSpringAmountRange,
                        step: 0.01,
                        valueText: L10n.percent(settings.melismaSpringAmount)
                    )
                    PlayerSettingSlider(
                        title: L10n.string("ui.settings.lyrics.melisma.speed"),
                        value: $settings.melismaSpringSpeed,
                        range: AppSettings.melismaSpringSpeedRange,
                        step: 0.1,
                        valueText: L10n.format("ui.settings.lyrics.melisma.speed_value", settings.melismaSpringSpeed)
                    )
                    Button("ui.settings.lyrics.melisma.reset") {
                        settings.resetMelismaSpring()
                    }
                }
            } footer: {
                if reduceMotion {
                    Text("ui.settings.lyrics.melisma.reduced_motion")
                } else if !settings.isMelismaLyricsActive {
                    Text("ui.settings.lyrics.melisma.inactive")
                } else if settings.melismaSpringEnabled {
                    Text("ui.settings.lyrics.melisma.spring_detail")
                } else {
                    Text("ui.settings.lyrics.melisma.default")
                }
            }

            #endif

            if settings.usesMelismaPresentation {
                Section {
                    PlayerBackgroundControls()
                } header: {
                    Text("ui.settings.lyrics.melisma.background")
                } footer: {
                    Text("ui.settings.lyrics.melisma.background_detail")
                }
            }
        }
        .navigationTitle("ui.settings.lyrics.melisma.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}
