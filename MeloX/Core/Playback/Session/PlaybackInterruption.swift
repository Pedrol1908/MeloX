import Foundation

/// Keep the user's intent independent of the decoder's asynchronous pause events.
/// A missing end notification alone must never start playback.
struct PlaybackInterruption {
    enum Signal {
        case check, shouldResume, shouldNotResume, endedWithoutHint, otherAudioEnded, foreground
    }

    private(set) var pending = false
    private var sawOtherAudio = false
    private var hasEndSignal = false
    private var approved = false
    private var quietSince: TimeInterval?

    mutating func begin(wantsPlayback: Bool, disconnected: Bool) {
        if disconnected { cancel(); return }
        let shouldContinue = pending || wantsPlayback
        self = Self()
        pending = shouldContinue
    }

    mutating func cancel() { self = Self() }

    mutating func ready(_ signal: Signal, otherAudio: Bool, now: TimeInterval) -> Bool {
        guard pending else { return false }
        switch signal {
        case .shouldNotResume:
            cancel()
            return false
        case .shouldResume:
            approved = true
        case .otherAudioEnded, .foreground, .endedWithoutHint:
            hasEndSignal = true
        case .check:
            break
        }

        if otherAudio {
            sawOtherAudio = true
            quietSince = nil
            return false
        }
        if approved { return true }
        // A second video, or an audio route transition, may follow immediately.
        // For legacy or missing notifications require a stable quiet interval.
        guard hasEndSignal || sawOtherAudio else { return false }
        guard let quietSince else {
            self.quietSince = now
            return false
        }
        return now - quietSince >= 1
    }
}
