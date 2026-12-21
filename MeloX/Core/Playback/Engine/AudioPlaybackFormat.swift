@preconcurrency import AVFoundation

nonisolated struct AudioPlaybackFormatDetails: Sendable {
    let sampleRate: Double
    let channels: AVAudioChannelCount
    let layout: AVAudioChannelLayout?

    init(_ format: AVAudioFormat) {
        sampleRate = format.sampleRate; channels = format.channelCount; layout = format.channelLayout
    }
    init(sampleRate: Double, channels: AVAudioChannelCount, layout: AVAudioChannelLayout? = nil) {
        self.sampleRate = sampleRate; self.channels = channels; self.layout = layout
    }
}

enum AudioPlaybackFormat {
    static func load(from url: URL,
        fileProbe: @escaping @Sendable (URL) -> AudioPlaybackFormatDetails? = { readLocalFile($0) }
    ) async -> AVAudioFormat? {
        let details: AudioPlaybackFormatDetails
        if url.isFileURL {
            // Disk and file-provider waits must not block the UI executor.
            guard let result = await Task.detached(priority: .userInitiated, operation: { fileProbe(url) }).value else { return nil }
            details = result
        } else {
            let asset = AVURLAsset(url: url)
            #if os(iOS)
            // Format discovery is optional. A stalled metadata request must
            // not prevent AudioStreaming from opening the actual audio URL.
            let deadline = Task {
                try await Task.sleep(for: .milliseconds(1500))
                asset.cancelLoading()
            }
            defer { deadline.cancel() }
            #endif
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  let description = try? await track.load(.formatDescriptions).first else { return nil }
            details = AudioPlaybackFormatDetails(AVAudioFormat(cmAudioFormatDescription: description))
        }
        guard !Task.isCancelled else { return nil }
        if let layout = details.layout {
            return AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: details.sampleRate,
                interleaved: true,
                channelLayout: layout
            )
        }
        return AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: details.sampleRate,
            channels: details.channels,
            interleaved: true
        )
    }
    nonisolated private static func readLocalFile(_ url: URL) -> AudioPlaybackFormatDetails? {
        autoreleasepool {
            guard let file = try? AVAudioFile(forReading: url) else { return nil }
            return AudioPlaybackFormatDetails(file.processingFormat)
        }
    }
}
