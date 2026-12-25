import Foundation
import MelismaModel

extension LyricsDocument {
    init(lines: [LyricLine], duration: TimeInterval, interludes: [LyricInterlude]) {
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
                #endif
                if !background, let next, let gap = gapStarts[next.id], gap < (end ?? next.time) {
                    end = gap
                    estimated = true
                }
                let range = LyricRange(lyric.time, end.map { max(lyric.time + 0.01, $0, wordEnd ?? 0) })
                let words = lyric.syllables.enumerated().map { i, word in
                    LyricWord(sourceID: String(i), text: word.text, range: LyricRange(word.startTime, word.endTime))
                }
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
                makeLine(LyricLine(time: vocal.time, duration: vocal.duration, text: vocal.text,
                                   syllables: vocal.syllables, translation: vocal.translation, agent: line.agent), background: true)
            }
            return LyricGroup(main: makeLine(line), background: backing)
        }
        self.init(
            groups: groups,
            mediaDuration: duration.isFinite && duration > 0 ? duration : nil,
            declaredTimingMode: lines.contains(where: \.isSyllableSynced) ? .word : .line
        )
    }
}
