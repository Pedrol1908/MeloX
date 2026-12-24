import Foundation

@main
struct PlaybackInterruptionChecks {
    static func main() {
        var state = PlaybackInterruption()
        func begin(_ playing: Bool = true) {
            state.begin(wantsPlayback: playing, disconnected: false)
        }
        func ready(_ signal: PlaybackInterruption.Signal, _ time: Double, busy: Bool = false) -> Bool {
            state.ready(signal, otherAudio: busy, now: time)
        }

        // A positive notification is useful only while playback was interrupted.
        begin(false)
        precondition(!ready(.shouldResume, 0))
        begin()
        begin(false)
        precondition(ready(.shouldResume, 1))
        state.cancel()
        precondition(!ready(.shouldResume, 2))

        // No notification and no evidence: don't race the other app.
        begin()
        precondition(!ready(.check, 0))
        precondition(!ready(.check, 20))
        precondition(!ready(.check, 21, busy: true))
        precondition(!ready(.check, 22))
        precondition(!ready(.check, 22.9))
        precondition(!ready(.check, 23, busy: true))
        precondition(!ready(.check, 24))
        precondition(ready(.check, 25.1))
        state.cancel()

        // Legacy payload without the flag, end of other audio and foreground
        // recovery must all wait for quiet, even after a long background pause.
        for signal in [PlaybackInterruption.Signal.endedWithoutHint, .otherAudioEnded, .foreground] {
            begin()
            precondition(!ready(signal, 0, busy: true))
            precondition(!ready(.check, 450))
            precondition(ready(.check, 451.1))
            state.cancel()
        }

        begin()
        precondition(!ready(.shouldResume, 0, busy: true))
        precondition(ready(.check, 1))
        precondition(ready(.check, 2)) // Temporary activation refusal, retry.
        precondition(!ready(.shouldNotResume, 3))
        precondition(!ready(.foreground, 5) && !state.pending)
        begin()
        state.begin(wantsPlayback: true, disconnected: true)
        precondition(!ready(.shouldResume, 6) && !state.pending)
        begin()
        state.cancel()
        precondition(!ready(.otherAudioEnded, 10) && !ready(.check, 20))
        print("PASS: automatic resumption, delayed signals, busy audio, route loss and cancellation")
    }
}
