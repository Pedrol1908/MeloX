import SwiftUI

@MainActor
@Observable
final class PlaybackScrub {
    private var songID: Int?
    private var heldPosition: TimeInterval?
    private(set) var preview: TimeInterval?
    var isEditing: Bool { songID != nil }

    /// A lyric preview belongs only to the song where this drag started.
    func previewPosition(for player: PlayerStore) -> TimeInterval? {
        guard let songID, songID == player.currentSong?.id else { return nil }
        return preview
    }

    func position(for player: PlayerStore) -> TimeInterval {
        previewPosition(for: player) ?? (songID == player.currentSong?.id ? heldPosition : nil) ?? player.progress
    }

    func binding(
        for player: PlayerStore,
        maximum: TimeInterval,
        seeksOutsideDrag: Bool = true
    ) -> Binding<TimeInterval> {
        Binding(get: { min(max(self.position(for: player), 0), maximum) }, set: { value in
            if self.songID != nil {
                self.preview = value
            } else if seeksOutsideDrag {
                // Keyboard and accessibility adjustments can arrive outside a drag.
                player.seek(to: value)
            }
        })
    }

    func editing(_ active: Bool, player: PlayerStore, holding position: TimeInterval? = nil) {
        if active {
            songID = player.currentSong?.id
            heldPosition = position
            preview = nil
        } else {
            if let preview, songID == player.currentSong?.id { player.seek(to: preview) }
            cancel()
        }
    }

    func cancel() {
        songID = nil
        heldPosition = nil
        preview = nil
    }
}
