import Foundation
import MelismaFormats
import MelismaModel

/// Input is the selected source, after MeowX has aligned its own YRC, LRC and
/// TTML side tracks. Never replace the source cache with the display version.
nonisolated struct MelismaLyricProcessor: Codable, Equatable, Sendable {
    var stripCredits = false
    var bracketVocals = false
    var rules = Rules()

    struct Rules: Codable, Equatable, Sendable {
        var keywords = ""
        var exclusions = ""
        var phrases = ""
        var patterns = ""

        private func entries(_ value: String) -> [String] {
            value.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }

        var hasValidPatterns: Bool {
            entries(patterns).allSatisfy {
                (try? NSRegularExpression(pattern: $0, options: .caseInsensitive)) != nil
            }
        }

        var creditRules: LyricsCreditRules {
            LyricsCreditRules(
                additionalKeywords: entries(keywords),
                excludedKeywords: entries(exclusions),
                additionalNoticePhrases: entries(phrases),
                additionalNoticePatterns: entries(patterns)
            )
        }
    }

    // Keep regex matching, folding and timing repair off the playback UI.
    @concurrent
    private func clean(_ document: MelismaModel.LyricsDocument) async throws -> LyricsContent {
        var options = LyricsPipelineConfiguration.playback
        options.clean.stripCreditLines = stripCredits
        if stripCredits { options.clean.creditRules = rules.creditRules }
        options.clean.inferBracketBackground = bracketVocals
        options.repair.applyOffsetMetadata = false
        options.repair.normalizeWhitespace = false
        options.repair.clipAuthoredTails = false
        return try LyricsPipeline(options).process(document).content
    }

    @MainActor
    func process(_ input: ResolvedLyrics) async -> ResolvedLyrics {
        // Local plain text has no timeline. Leave its original reader intact.
        guard !input.lines.isEmpty, !Task.isCancelled else { return input }
        let document = MelismaModel.LyricsDocument(lines: input.lines, duration: 0, interludes: [], forProcessing: true)
        guard let content = try? await clean(document) else { return input }
        switch content {
        case .instrumentalPlaceholder:
            return instrumental(input.source)
        case .empty:
            if input.isPureMusic { return instrumental(input.source) }
            return ResolvedLyrics(source: input.source, quality: input.quality, lines: [], isPureMusic: false)
        case .lyrics(let cleaned):
            var lines: [LyricLine] = []
            lines.reserveCapacity(cleaned.groups.count)
            for group in cleaned.groups {
                // Reuse stable IDs and the app's richer singer metadata even
                // when rows have been removed, folded or reordered.
                guard let id = group.sourceID, let index = Int(id), input.lines.indices.contains(index) else {
                    return input
                }
                let original = input.lines[index]
                let line = group.main
                let background = group.background.map { vocal in
                    LyricBackgroundVocal(
                        time: vocal.range.start, duration: vocal.range.duration,
                        text: vocal.text, syllables: syllables(vocal),
                        translation: vocal.translations.first?.text,
                        position: original.backgroundVocal?.position ?? .afterPrimary,
                        romanization: vocal.romanizations.first?.text
                    )
                }
                let roman = line.romanizations.first
                let reading = roman?.text == original.romanization
                    ? original.romanizationSyllables : syllables(roman?.words ?? [])
                // Untimed YRC contributor records are not an entrance cue.
                let untimed = original.timingKind == .precise && original.duration == nil
                    && original.syllables.isEmpty && background == nil
                let duration = line.range.duration ?? LyricVocalDurationEstimator.estimatedDuration(for: line.text)
                lines.append(LyricLine(
                    id: original.id, time: line.range.start,
                    duration: untimed ? nil : duration,
                    timingKind: original.timingKind,
                    text: line.text, syllables: syllables(line),
                    romanization: roman?.text, romanizationSyllables: reading,
                    translation: line.translations.first?.text,
                    agent: original.agent, backgroundVocal: background
                ))
            }
            return ResolvedLyrics(source: input.source, quality: input.quality, lines: lines, isPureMusic: false)
        }
    }

    @MainActor
    private func instrumental(_ source: LyricSource) -> ResolvedLyrics {
        ResolvedLyrics(
            source: source, quality: .fallback,
            lines: [LyricLine(time: 0, text: L10n.string("ui.lyrics.instrumental"))],
            isPureMusic: true
        )
    }

    @MainActor
    private func syllables(_ line: MelismaModel.LyricLine) -> [LyricSyllable] {
        line.isWordTimed ? syllables(line.words) : []
    }

    @MainActor
    private func syllables(_ words: [MelismaModel.LyricWord]) -> [LyricSyllable] {
        words.map { word in
            LyricSyllable(text: word.text, startTime: word.range.start,
                          endTime: word.range.end ?? word.range.start)
        }
    }
}
