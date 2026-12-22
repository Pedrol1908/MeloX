import SwiftUI

struct GeneralSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Picker(
                    "ui.settings.language.picker",
                    selection: Binding(
                        get: { settings.appLanguage },
                        set: settings.setAppLanguage
                    )
                ) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title)
                            .tag(language)
                    }
                }
            } header: {
                Text("ui.settings.language.section")
            } footer: {
                Text("ui.settings.language.footer")
            }

            Section {
                Picker(
                    "ui.settings.general.theme.picker",
                    selection: $settings.appearance
                ) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Label(
                            appearance.title,
                            systemImage: appearance.systemImage
                        )
                        .tag(appearance)
                    }
                }

                NavigationLink {
                    FavoritesCoverSettingsView()
                } label: {
                    LabeledContent("ui.favorites.cover.title", value: settings.favoritesCover.style.title)
                }

                Toggle("ui.settings.general.collection_track_artwork", isOn: $settings.showsCollectionTrackArtwork)

                Toggle(
                    "ui.settings.general.compact_home_actions",
                    isOn: $settings.compactHomeQuickActions
                )
            } header: {
                Text("ui.settings.general.appearance.section")
            } footer: {
                Text("ui.settings.general.appearance.footer")
            }

            Section {
                Toggle(
                    "ui.settings.general.restore_last_page",
                    isOn: $settings.restoresLastSelectedTab
                )

                Picker("ui.settings.general.default_launch_page", selection: $settings.defaultLaunchTab) {
                    ForEach(settings.visibleTabs) { tab in
                        tab.navigationLabel(title: tab.settingsTitle)
                            .tag(tab)
                    }
                }
                .disabled(settings.restoresLastSelectedTab)
            } header: {
                Text("ui.settings.general.launch_navigation.section")
            } footer: {
                if settings.restoresLastSelectedTab {
                    Text("ui.settings.general.launch_navigation.restore.footer")
                } else {
                    Text("ui.settings.general.launch_navigation.default.footer")
                }
            }

            Section {
                Toggle(
                    "ui.settings.general.clipboard_recognition",
                    isOn: $settings.recognizesClipboardLinksOnLaunch
                )
            } header: {
                Text("ui.settings.general.clipboard.section")
            } footer: {
                Text(
                    "ui.settings.general.clipboard.footer"
                )
            }

            Section("ui.navigation.search") {
                Toggle("ui.settings.general.search_suggestions", isOn: $settings.searchSuggestionsEnabled)
            }

            Section {
                Toggle(
                    "ui.settings.general.cache_page_content",
                    isOn: $settings.automaticallyCachesPageContent
                )
            } footer: {
                Text("ui.settings.general.cache_page_content.footer")
            }

            if !settings.embeddedLibraryPages.isEmpty {
                Section {
                    Toggle(
                        "ui.settings.general.library.restore_last_page",
                        isOn: $settings.restoresLastLibraryPage
                    )

                    Picker(
                        "ui.settings.general.library.default_page",
                        selection: Binding<LibraryPage?>(
                            get: {
                                settings.visibleTabs.contains(.library) && settings.opensLibraryOverview
                                    ? nil : settings.defaultLibraryPage
                            },
                            set: { page in
                                settings.opensLibraryOverview = page == nil
                                if let page { settings.defaultLibraryPage = page }
                            }
                        )
                    ) {
                        if settings.visibleTabs.contains(.library) {
                            AppTab.library.navigationLabel(title: L10n.string("ui.ios.library.overview"))
                                .tag(nil as LibraryPage?)
                        }
                        ForEach(settings.embeddedLibraryPages) { page in
                            Label(page.title, systemImage: page.systemImage)
                                .tag(Optional(page))
                        }
                    }
                    .disabled(settings.restoresLastLibraryPage)
                } header: {
                    Text("ui.ios.library.title")
                } footer: {
                    if settings.restoresLastLibraryPage {
                        Text("ui.settings.general.library.restore.footer")
                    } else {
                        Text("ui.settings.general.library.default.footer")
                    }
                }
            }
        }
        .navigationTitle("ui.settings.catalog.general.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}
