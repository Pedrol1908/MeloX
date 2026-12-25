import SwiftUI

struct NowPlayingBottomControls: View {
    static let utilityHeight: CGFloat = 62
    static let coreHeight = NowPlayingPortraitLayout.coreHeight
    static let overlayHeight = utilityHeight + coreHeight

    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion

    let song: Song
    @Binding var page: NowPlayingPage
    let showsLyricsUtilities: Bool
    let hasLyricsTranslations: Bool
    let hasLyricsRomanizations: Bool
    let isInterfaceHidden: Bool

    var body: some View {
        VStack(spacing: 0) {
            NowPlayingLyricsUtilityControls(
                isVisible:
                    showsLyricsUtilities
                    && !isInterfaceHidden,
                hasTranslations: hasLyricsTranslations,
                hasRomanizations: hasLyricsRomanizations
            )
            .padding(.top, 3.5)
            .padding(.horizontal, -3)
            .frame(height: Self.utilityHeight, alignment: .top)

            coreControls
        }
        .frame(height: Self.overlayHeight)
    }

    private var coreControls: some View {
        VStack(spacing: 0) {
            interfaceLayer(.progress) {
                NowPlayingProgressControl(song: song)
            }

            Color.clear
                .frame(height: NowPlayingPortraitLayout.beforeTransport)

            interfaceLayer(.transport) {
                NowPlayingTransportControls(presentation: .portrait)
            }

            Color.clear
                .frame(height: NowPlayingPortraitLayout.beforeVolume)

            interfaceLayer(.volume) {
                NowPlayingVolumeControl()
                    .frame(height: NowPlayingPortraitLayout.volumeHeight)
            }

            Color.clear
                .frame(height: NowPlayingPortraitLayout.beforeSelector)

            interfaceLayer(.pageSelector) {
                NowPlayingPageSelector(page: $page)
            }
        }
        .frame(height: Self.coreHeight)
        .background {
            Color.clear
                .contentShape(.rect)
                .onTapGesture {}
        }
    }

    private func interfaceLayer<Content: View>(
        _ layer: NowPlayingInterfaceTransition.ControlLayer,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .offset(
                y: isInterfaceHidden
                    ? NowPlayingInterfaceTransition.hiddenOffset(
                        for: layer
                    )
                    : 0
            )
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    isVisible: !isInterfaceHidden,
                    reducesMotion: accessibilityReduceMotion
                ),
                value: isInterfaceHidden
            )
            .opacity(isInterfaceHidden ? 0 : 1)
            .animation(
                NowPlayingInterfaceTransition.controlAnimation(
                    isVisible: !isInterfaceHidden,
                    reducesMotion: accessibilityReduceMotion,
                    opacity: true
                ),
                value: isInterfaceHidden
            )
    }
}

private struct NowPlayingLyricsUtilityControls: View {
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion

    let isVisible: Bool
    let hasTranslations: Bool
    let hasRomanizations: Bool

    var body: some View {
        HStack {
            if isVisible && (hasTranslations || hasRomanizations) {
                NowPlayingLyricsLanguageButton(
                    hasTranslations: hasTranslations,
                    hasRomanizations: hasRomanizations
                )
                .transition(accessibilityReduceMotion ? .identity : .asymmetric(
                    insertion: .offset(y: 74).combined(with: .opacity),
                    removal: .offset(y: 165).combined(with: .opacity)
                ))
            }
            Spacer()
        }
        .frame(height: 44)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .animation(
            NowPlayingInterfaceTransition.languageAnimation(
                isVisible: isVisible,
                reducesMotion: accessibilityReduceMotion
            ),
            value: isVisible
        )
    }
}
