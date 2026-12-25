import SwiftUI
import UIKit

struct NowPlayingLyricsLanguageButton: View {
    @Environment(AppSettings.self) private var settings

    let hasTranslations: Bool
    let hasRomanizations: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presenting = false
    @State private var pressed = false

    var body: some View {
        ZStack {
            // Keep one glass surface. The menu's snapshot contains only its
            // transparent anchor, never the previous tint or a copy of the glyph.
            Circle()
                .fill(Color.white.opacity(isHighlighted ? 0.80 : 0))
                .glassEffect(.regular, in: .circle)
                .overlay {
                    Image(systemName: "translate")
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(isHighlighted ? .black.opacity(0.63) : .white)
                }
                .frame(width: 38, height: 38)
                .transaction { $0.animation = nil }
                .scaleEffect(pressed && !reduceMotion ? 0.95 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: pressed)
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            LyricsMenuAnchor(
                model: .init(
                    translation: hasTranslations ? settings.lyricsTranslationEnabled : nil,
                    romanization: hasRomanizations ? settings.lyricsRomanizationEnabled : nil,
                    translationRange: supportsEditableAnnotationRange ? settings.lyricsTranslationDisplayMode : nil,
                    romanizationRange: supportsEditableAnnotationRange ? settings.lyricsRomanizationDisplayMode : nil
                ),
                settings: settings,
                value: accessibilityValue, hint: accessibilityHint,
                presenting: $presenting, pressed: $pressed
            )
            .frame(width: 44, height: 44)
        }
        .frame(width: 44, height: 44)
        .preference(key: LyricsMenuPresentedKey.self, value: presenting)
    }

    private var usesAppleMusic26Presentation: Bool {
        settings.lyricsStyle == .appleMusic
            && settings.appleMusicLyrics.usesAppleMusic26Motion
    }

    private var supportsEditableAnnotationRange: Bool {
        settings.lyricsStyle == .appleMusic
            && !usesAppleMusic26Presentation
    }

    // A separate pronunciation setting must not keep the translation indicator on.
    private var isHighlighted: Bool {
        hasTranslations ? settings.lyricsTranslationEnabled
            : hasRomanizations && settings.lyricsRomanizationEnabled
    }

    private var accessibilityValue: String {
        var enabledAnnotations: [String] = []
        if hasRomanizations && settings.lyricsRomanizationEnabled {
            enabledAnnotations.append(L10n.string("ui.lyrics.romanization"))
        }
        if hasTranslations && settings.lyricsTranslationEnabled {
            enabledAnnotations.append(L10n.string("ui.lyrics.translation"))
        }
        guard !enabledAnnotations.isEmpty else {
            return L10n.string("ui.lyrics.annotations_hidden")
        }

        if usesAppleMusic26Presentation {
            return enabledAnnotations.joined(separator: L10n.string("ui.common.list_separator"))
        }
        guard supportsEditableAnnotationRange else {
            return enabledAnnotations.joined(separator: L10n.string("ui.common.list_separator"))
        }
        let scopes: [String] = [
            hasRomanizations && settings.lyricsRomanizationEnabled
                ? L10n.format(
                    "ui.lyrics.romanization_scope",
                    settings.lyricsRomanizationDisplayMode.title
                )
                : nil,
            hasTranslations && settings.lyricsTranslationEnabled
                ? L10n.format(
                    "ui.lyrics.translation_scope",
                    settings.lyricsTranslationDisplayMode.title
                )
                : nil,
        ].compactMap { $0 }
        return scopes.joined(separator: L10n.string("ui.common.list_separator"))
    }

    private var accessibilityHint: String {
        if usesAppleMusic26Presentation {
            return L10n.string("ui.lyrics.annotation_hint")
        }
        if supportsEditableAnnotationRange {
            return L10n.string("ui.lyrics.annotation_range_hint")
        }
        return L10n.string("ui.lyrics.annotation_hint")
    }
}

nonisolated struct LyricsMenuPresentedKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct LyricsMenuAnchor: UIViewRepresentable {
    let model: LyricsMenuButton.Model
    let settings: AppSettings
    let value: String
    let hint: String
    @Binding var presenting: Bool
    @Binding var pressed: Bool

    func makeUIView(context: Context) -> LyricsMenuButton {
        let button = LyricsMenuButton(type: .custom)
        button.showsMenuAsPrimaryAction = true
        button.isAccessibilityElement = true
        button.accessibilityIdentifier = "lyrics.language"
        return button
    }

    func updateUIView(_ button: LyricsMenuButton, context: Context) {
        button.accessibilityLabel = L10n.string("ui.settings.lyrics.content.section.translation_pronunciation")
        button.accessibilityValue = value
        button.accessibilityHint = hint
        button.onPresentation = { [binding = $presenting] in binding.wrappedValue = $0 }
        button.onPress = { [binding = $pressed] in binding.wrappedValue = $0 }
        button.configure(model, settings: settings)
    }

    static func dismantleUIView(_ button: LyricsMenuButton, coordinator: ()) {
        button.onPresentation = nil
        button.onPress = nil
        button.contextMenuInteraction?.dismissMenu()
        button.endPresentation()
    }
}

/// Separate the system menu lifecycle from the lyric renderer. Reflowing a
/// full song during the menu's dismissal can stall the return animation.
final class LyricsMenuButton: UIButton {
    struct Model: Equatable {
        let translation: Bool?
        let romanization: Bool?
        let translationRange: LyricsTranslationDisplayMode?
        let romanizationRange: LyricsTranslationDisplayMode?
    }

    enum Choice {
        case translation, romanization
        case translationRange(LyricsTranslationDisplayMode)
        case romanizationRange(LyricsTranslationDisplayMode)
    }

    var onPresentation: ((Bool) -> Void)?
    var onPress: ((Bool) -> Void)?
    private var presenting = false
    private var generation = 0
    private var pending: Choice?
    private weak var settings: AppSettings?
    private(set) var model: Model?

    override var intrinsicContentSize: CGSize { CGSize(width: 44, height: 44) }

    override var isHighlighted: Bool {
        didSet {
            if oldValue != isHighlighted { onPress?(isHighlighted && !presenting) }
        }
    }

    func configure(_ model: Model, settings: AppSettings) {
        self.settings = settings
        guard self.model != model else { return }
        self.model = model
        var items: [UIMenuElement] = []
        func add(_ title: String, _ enabled: Bool?, _ choice: Choice,
                 _ rangeTitle: String, _ range: LyricsTranslationDisplayMode?,
                 _ rangeChoice: @escaping (LyricsTranslationDisplayMode) -> Choice) {
            guard let enabled else { return }
            items.append(UIAction(title: L10n.string(title), state: enabled ? .on : .off) { [weak self] _ in
                self?.selectOption(choice)
            })
            guard enabled, let range else { return }
            let choices = LyricsTranslationDisplayMode.allCases.map { item in
                UIAction(title: item.title, state: item == range ? .on : .off) { [weak self] _ in
                    self?.selectOption(rangeChoice(item))
                }
            }
            items.append(UIMenu(title: L10n.string(rangeTitle), options: .singleSelection, children: choices))
        }
        add("ui.settings.lyrics.content.show_romanization", model.romanization, .romanization,
            "ui.settings.lyrics.content.romanization_display_range", model.romanizationRange, Choice.romanizationRange)
        add("ui.lyrics.show_translation", model.translation, .translation,
            "ui.settings.lyrics.content.translation_display_range", model.translationRange, Choice.translationRange)
        menu = UIMenu(children: items)
    }

    func selectOption(_ choice: Choice) {
        if presenting { pending = choice; return }
        guard let settings else { return }
        var update = Transaction(animation: nil)
        update.disablesAnimations = true
        withTransaction(update) {
            switch choice {
            case .translation: settings.lyricsTranslationEnabled.toggle()
            case .romanization: settings.lyricsRomanizationEnabled.toggle()
            case .translationRange(let value): settings.lyricsTranslationDisplayMode = value
            case .romanizationRange(let value): settings.lyricsRomanizationDisplayMode = value
            }
        }
    }

    func beginPresentation() {
        if presenting { endPresentation() }
        generation &+= 1
        presenting = true
        onPress?(false)
        onPresentation?(true)
    }

    func endPresentation() {
        guard presenting else { return }
        presenting = false
        onPress?(false)
        onPresentation?(false)
        if let pending {
            self.pending = nil
            selectOption(pending)
        }
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        beginPresentation()
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        guard let animator else { endPresentation(); return }
        let current = generation
        animator.addCompletion { [weak self] in
            guard let self, self.generation == current else { return }
            self.endPresentation()
        }
    }
}
