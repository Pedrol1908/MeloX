import Foundation
import MelismaKit

extension LyricsDocument {
    init(lines: [LyricLine], duration: TimeInterval, interludes: [LyricInterlude]) {
        // LRC durations often extend to the next line. Only shorten a row if
        // the host detected an actual gap. Keep authored word ends intact.
        let gapStarts = Dictionary(
            interludes.map { ($0.followingLyricID, $0.startTime) },
            uniquingKeysWith: max
        )
        let groups = lines.enumerated().map { index, line in
            let nextStart = index + 1 < lines.count ? lines[index + 1].time : duration
            func makeLine(_ lyric: LyricLine, background: Bool = false) -> MelismaKit.LyricLine {
                var end = lyric.duration.map { lyric.time + $0 } ?? nextStart
                if !background, index + 1 < lines.count, let gap = gapStarts[lines[index + 1].id] {
                    end = min(end, gap)
                }
                end = max(lyric.time + 0.01, end, lyric.syllables.map(\.endTime).max() ?? 0)
                let range = LyricRange(lyric.time, end)
                let words = lyric.syllables.enumerated().map { i, word in
                    LyricWord(id: String(i), text: word.text, range: LyricRange(word.startTime, word.endTime))
                }
                return MelismaKit.LyricLine(id: "\(index)-\(background)", range: range,
                                            words: words.isEmpty ? [LyricWord(id: "0", text: lyric.text, range: range)] : words,
                                            translations: lyric.translation.map { [LyricTextLayer(language: "zh-Hans", text: $0)] } ?? [],
                                            romanizations: lyric.romanization.map { [LyricTextLayer(language: "", text: $0)] } ?? [],
                                            isWordTimed: !words.isEmpty, isBackground: background,
                                            isDuet: lyric.agent?.alignment == .flipped, agent: lyric.agent?.identifier ?? "")
            }
            let backing = line.backgroundVocal.map { vocal in
                makeLine(LyricLine(time: vocal.time, duration: vocal.duration, text: vocal.text,
                                   syllables: vocal.syllables, translation: vocal.translation, agent: line.agent), background: true)
            }
            return LyricGroup(main: makeLine(line), background: backing)
        }
        self.init(groups: groups, title: "", duration: max(duration, groups.last?.main.range.end ?? 0),
                  diagnostics: [], timingMode: lines.contains(where: \.isSyllableSynced) ? .word : .line)
    }
}
