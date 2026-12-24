import Foundation

nonisolated enum PlaybackFormatLabel {
    /// Only an explicit format/profile identifies Atmos. The NetEase sky/c51
    /// level, plain E-AC-3, a channel count, or connected headphones do not.
    static func isAtmos(_ format: String?) -> Bool {
        guard let format else { return false }
        switch format.lowercased().filter({ $0.isLetter || $0.isNumber }) {
        case "dolbyatmos", "eac3joc", "ec3joc", "eac3atmos", "eac3dolbyatmos":
            return true
        default:
            return false
        }
    }
}
