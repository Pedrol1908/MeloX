import Foundation
import MelismaModel

extension LyricsDocument {
    init(lines: [LyricLine], duration: TimeInterval, interludes: [LyricInterlude],
         estimateMissing: Bool = false, showAuthored: Bool = true, forProcessing: Bool = false) {
        // LRC durations often extend to the next line. Only shorten a row if
        // the host detected an actual gap. Keep authored word ends intact.
        let gapStarts = Dictionary(
            interludes.map { ($0.followingLyricID, $0.startTime) },
            uniquingKeysWith: max
        )
        let groups = lines.enumerated().map { index, line in
            let next = index + 1 < lines.count ? lines[index + 1] : nil
            func makeLine(_ lyric: LyricLine, background: Bool = false) -> MelismaModel.LyricLine {
                let durationEnd = lyric.duration.flatMap { $0.isFinite && $0 > 0 ? lyric.time + $0 : nil }
                let wordEnd = lyric.syllables.map(\.endTime).filter { $0.isFinite && $0 > lyric.time }.max()
                // Leave open ends to Melisma. A later duration update can then
                // close the final line without rebuilding the entire document.
                var end = durationEnd ?? wordEnd ?? next?.time
                var estimated = durationEnd == nil && wordEnd == nil
                #if os(iOS)
                if lyric.timingKind == .lineSynchronized { estimated = true }
                // Let the pipeline close inferred LRC ends after folding and
                // filtering. Display durations may point to a removed row.
                if forProcessing && estimated { end = nil }
                #endif
                if !background, let next, let gap = gapStarts[next.id], gap < (end ?? next.time) {
                    end = gap
                    estimated = true
                }
                let range = LyricRange(lyric.time, end.map { max(lyric.time + 0.01, $0, wordEnd ?? 0) })
                var words = lyric.syllables.enumerated().map { i, word in
                    LyricWord(sourceID: String(i), text: word.text, range: LyricRange(word.startTime, word.endTime))
                }
                #if os(iOS)
                if words.isEmpty, estimateMissing, !background, let end {
                    let cutoff = next.map { $0.time > lyric.time ? min(end, $0.time) : end } ?? end
                    words = estimatedMelismaWords(text: lyric.text, start: lyric.time, end: cutoff)
                } else if !showAuthored {
                    words = []
                }
                #endif
                return MelismaModel.LyricLine(
                    sourceID: background ? "\(index)-bg" : String(index),
                    range: range,
                    words: words.isEmpty ? [LyricWord(sourceID: "0", text: lyric.text, range: range)] : words,
                    translations: lyric.translation.map { [LyricTextLayer(language: "zh-Hans", text: $0)] } ?? [],
                    romanizations: lyric.romanization.map { [LyricTextLayer(text: $0)] } ?? [],
                    isWordTimed: !words.isEmpty, isBackground: background,
                    isDuet: lyric.agent?.alignment == .flipped, agent: lyric.agent?.identifier ?? "",
                    isEndEstimated: estimated
                )
            }
            let backing = line.backgroundVocal.map { vocal in
                #if os(iOS)
                let reading = vocal.romanization
                #else
                let reading: String? = nil
                #endif
                return makeLine(LyricLine(
                    time: vocal.time, duration: vocal.duration, text: vocal.text,
                    syllables: vocal.syllables, romanization: reading,
                    translation: vocal.translation, agent: line.agent
                ), background: true)
            }
            return LyricGroup(main: makeLine(line), background: backing)
        }
        self.init(
            groups: groups,
            mediaDuration: duration.isFinite && duration > 0 ? duration : nil,
            declaredTimingMode: groups.contains { $0.main.isWordTimed } ? .word : .line
        )
    }
}

#if os(iOS)
/// Estimate presentation timing only. Never write back to the source, cache,
/// or clock used for a real YRC/TTML line.
private func estimatedMelismaWords(text: String, start: Double, end: Double) -> [LyricWord] {
    guard start.isFinite, end.isFinite, end > start else { return [] }
    var tokens: [String] = []
    var current = ""
    var hasInk = false
    var boundary = false
    for ch in text {
        let code = ch.unicodeScalars.first?.value ?? 0
        let cjk = (0x2E80...0x9FFF).contains(code) || (0xAC00...0xD7AF).contains(code)
            || (0xF900...0xFAFF).contains(code) || (0x20000...0x323AF).contains(code)
        let ink = ch.isLetter || ch.isNumber
        if hasInk && ink && (boundary || cjk) {
            tokens.append(current)
            current = ""
            hasInk = false
            boundary = false
        }
        current.append(ch)
        if ink { hasInk = true }
        if cjk || ch.isWhitespace { boundary = hasInk }
    }
    if !current.isEmpty { tokens.append(current) }
    guard tokens.count > 1 else { return [] }
    // Keep whitespace and punctuation attached. A Latin word lifts as one
    // unit, a Chinese character as one, without changing the displayed text.
    let weights = tokens.map { token in
        let count = token.filter { $0.isLetter || $0.isNumber }.count
        return Double(max(1, min(8, count)))
    }
    let total = weights.reduce(0, +)
    var consumed = 0.0
    var cursor = start
    return tokens.enumerated().map { index, token in
        let from = cursor
        consumed += weights[index]
        cursor = index == tokens.count - 1 ? end : start + (end - start) * consumed / total
        return LyricWord(sourceID: "estimate-\(index)", text: token, range: LyricRange(from, cursor))
    }
}
#endif
