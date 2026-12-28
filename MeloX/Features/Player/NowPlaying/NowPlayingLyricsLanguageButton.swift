import SwiftUI
import UIKit

struct NowPlayingLyricsLanguageButton: View {
    @Environment(AppSettings.self) private var settings

    let hasTranslations: Bool
    let hasRomanizations: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presenting = false
    @State private var pressed = false

    // Give the native glass menu time to contract before revealing the
    // updated glyph. The actual selection and the hide timer never wait.
    private var menuMotion: Animation? {
        guard !reduceMotion else { return nil }
        return presenting
            ? .easeOut(duration: 0.075)
            : .easeInOut(duration: 0.22).delay(0.08)
    }

    var body: some View {
        ZStack {
            // Keep one glass surface. The menu's snapshot contains only its
            // transparent anchor, never the previous tint or a copy of the glyph.
            Color.clear
                .frame(width: 38, height: 38)
                .glassEffect(.regular, in: .circle)
                .overlay {
                    // The tint and glyph must update in the same frame. Keep
                    // both above the glass so it cannot animate the old tint.
                    Circle().fill(Color.white.opacity(isHighlighted ? 0.80 : 0))
                    Image(systemName: "translate")
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(isHighlighted ? .black.opacity(0.63) : .white)
                }
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
                .scaleEffect(pressed && !reduceMotion ? 0.95 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: pressed)
                .scaleEffect(presenting && !reduceMotion ? 0.86 : 1)
                .opacity(presenting ? 0 : 1)
                .animation(menuMotion, value: presenting)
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
        .preference(key: LyricsMenuPresentedKey.self, value: pressed || presenting)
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
        button.preferredMenuElementOrder = .fixed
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

/// Only the visible menu suppresses the glyph and pauses the auto-hide timer.
/// UIKit can finish its dismissal animator long after the menu has left the screen.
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
    private(set) var presenting = false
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
        func toggle(_ enabled: Bool?, _ choice: Choice, _ show: String, _ hide: String,
                    pronunciation: Bool) -> UIAction {
            let isOn = enabled == true
            return UIAction(
                title: L10n.string(isOn ? hide : show),
                image: Self.menuIcon(pronunciation: pronunciation, hiddenAction: isOn),
                // Close explicitly on selection instead of waiting through
                // UIKit's full-menu selection flash before updating lyrics.
                attributes: enabled == nil ? .disabled : .keepsMenuPresented
            ) { [weak self] _ in
                self?.selectOption(choice)
            }
        }

        // Keep the two actions in fixed positions, even on single-language songs.
        var items: [UIMenuElement] = [
            toggle(model.romanization, .romanization, "ui.lyrics.show_pronunciation",
                   "ui.lyrics.hide_pronunciation", pronunciation: true),
            toggle(model.translation, .translation, "ui.lyrics.show_translation",
                   "ui.lyrics.hide_translation", pronunciation: false)
        ]
        func addRange(_ title: String, _ range: LyricsTranslationDisplayMode?,
                      _ choice: @escaping (LyricsTranslationDisplayMode) -> Choice) {
            guard let range else { return }
            let choices = LyricsTranslationDisplayMode.allCases.map { item in
                UIAction(title: item.title, state: item == range ? .on : .off) { [weak self] _ in
                    self?.selectOption(choice(item))
                }
            }
            items.append(UIMenu(title: L10n.string(title), options: .singleSelection, children: choices))
        }
        if model.romanization == true {
            addRange("ui.settings.lyrics.content.romanization_display_range",
                     model.romanizationRange, Choice.romanizationRange)
        }
        if model.translation == true {
            addRange("ui.settings.lyrics.content.translation_display_range",
                     model.translationRange, Choice.translationRange)
        }
        menu = UIMenu(children: items)
    }

    /// Template artwork lets UIKit supply the menu's tint and disabled state.
    private static func menuIcon(pronunciation: Bool, hiddenAction: Bool) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22))
        return renderer.image { context in
            let pen = context.cgContext
            pen.setLineCap(.round)
            pen.setLineJoin(.round)
            pen.setLineWidth(1.65)
            pen.setStrokeColor(UIColor.black.cgColor)
            let bubble = UIBezierPath(roundedRect: CGRect(x: 1.5, y: 3, width: 19, height: 14),
                                      cornerRadius: 3)
            pen.addPath(bubble.cgPath)
            pen.strokePath()
            pen.clear(CGRect(x: 6, y: 16, width: 5, height: 2))
            pen.addLines(between: [CGPoint(x: 6, y: 17), CGPoint(x: 6, y: 20.5), CGPoint(x: 10.5, y: 17)])
            pen.strokePath()
            if pronunciation {
                for (x, y, length) in [(5.5, 8.0, 5.0), (14.0, 8.0, 2.0), (5.5, 12.0, 2.0), (10.5, 12.0, 2.0)] {
                    pen.move(to: CGPoint(x: x, y: y))
                    pen.addLine(to: CGPoint(x: x + length, y: y))
                }
            } else {
                pen.addLines(between: [CGPoint(x: 8, y: 13.5), CGPoint(x: 11, y: 6.5), CGPoint(x: 14, y: 13.5)])
                pen.move(to: CGPoint(x: 9, y: 11.5))
                pen.addLine(to: CGPoint(x: 13, y: 11.5))
            }
            pen.strokePath()
            if hiddenAction {
                let slash = [CGPoint(x: 1.5, y: 1.5), CGPoint(x: 20, y: 20)]
                pen.setBlendMode(.clear)
                pen.setLineWidth(4.5)
                pen.addLines(between: slash)
                pen.strokePath()
                pen.setBlendMode(.normal)
                pen.setLineWidth(1.65)
                pen.addLines(between: slash)
                pen.strokePath()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    private func selectOption(_ choice: Choice) {
        // Keep tap and slide-to-select on the same UIKit menu. Dismiss
        // before updating the model so an open row never flips its title.
        if presenting { contextMenuInteraction?.dismissMenu() }
        endPresentation()
        guard let settings else { return }
        // Avoid inheriting the menu animation, but preserve the lyric rows'
        // own opacity and height transitions, including Reduce Motion.
        withTransaction(Transaction(animation: nil)) {
            switch choice {
            case .translation: settings.lyricsTranslationEnabled.toggle()
            case .romanization: settings.lyricsRomanizationEnabled.toggle()
            case .translationRange(let value): settings.lyricsTranslationDisplayMode = value
            case .romanizationRange(let value): settings.lyricsRomanizationDisplayMode = value
            }
        }
    }

    private func beginPresentation() {
        guard !presenting else { return }
        presenting = true
        onPresentation?(true)
        onPress?(false)
    }

    func endPresentation() {
        guard presenting else { return }
        presenting = false
        onPress?(false)
        onPresentation?(false)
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
        endPresentation()
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    }
}
