import Foundation

/// Match only an already-connected device that can be attributed to the selected
/// audio route. A peripheral identifier and an AVAudioSession UID can differ.
enum HeadphoneIdentity {
    static func uniqueMatch<T>(
        in candidates: [T], routeUID: String, routeName: String,
        identifier: (T) -> String, name: (T) -> String?
    ) -> T? {
        if !routeUID.isEmpty {
            let matches = candidates.filter {
                let id = identifier($0)
                return !id.isEmpty && routeUID.caseInsensitiveCompare(id) == .orderedSame
            }
            if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        }
        func normalized(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }
        let target = normalized(routeName)
        guard !target.isEmpty else { return nil }
        let matches = candidates.filter { normalized(name($0) ?? "") == target }
        return matches.count == 1 ? matches.first : nil
    }

    /// Bluetooth Device Information Service, Model Number String (0x2A24).
    static func modelNumber(_ value: Data) -> String? {
        guard value.count <= 128, let model = String(data: value, encoding: .utf8) else { return nil }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Bluetooth PnP ID (0x2A50). Product numbers are vendor-specific and little endian.
    static func productModel(_ value: Data) -> String? {
        guard value.count == 7 else { return nil }
        let bytes = Array(value)
        let vendor = UInt16(bytes[1]) | UInt16(bytes[2]) << 8
        let product = UInt16(bytes[3]) | UInt16(bytes[4]) << 8
        guard (bytes[0] == 1 && vendor == 0x004C) || (bytes[0] == 2 && vendor == 0x05AC) else {
            return nil
        }
        switch product {
        case 0x2002, 0x200F, 0x2030, 0x2036: return "airpods"
        case 0x2013: return "airpods3"
        case 0x2019, 0x201B: return "airpods4"
        case 0x200E, 0x2014, 0x2024: return "airpodspro"
        case 0x2027: return "airpodspro3"
        case 0x200A, 0x201F: return "airpodsmax"
        case 0x2003, 0x200D: return "powerbeats"
        case 0x200B: return "powerbeatspro"
        case 0x201D: return "powerbeatspro2"
        case 0x2005, 0x2010: return "beatsflex"
        case 0x2006, 0x200C, 0x2017, 0x2025, 0x2038: return "beatsheadphones"
        case 0x2011: return "beatsstudiobuds"
        case 0x2012: return "beatsfitpro"
        case 0x2016: return "beatsstudiobudsplus"
        case 0x2026: return "beatssolobuds"
        default: return nil
        }
    }
}
