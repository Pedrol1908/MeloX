import AVFoundation
import CryptoKit
import UIKit

/// Snapshot of an audio output, including the system-provided display name.
struct AudioOutputPort {
    static let pro3Symbol = "airpods.pro.gen3"

    static var current: [AudioOutputPort] {
        AVAudioSession.sharedInstance().currentRoute.outputs.map { AudioOutputPort($0) }
    }

    let type: AVAudioSession.Port
    let name: String
    let uid: String
    private let labels: [String]

    init(_ port: AVAudioSessionPortDescription) {
        self.init(port.portType, port.portName, uid: port.uid,
                  labels: (port.channels ?? []).map(\.channelName)
                       + (port.dataSources ?? []).map(\.dataSourceName))
    }

    init(_ type: AVAudioSession.Port, _ name: String, uid: String = "", labels: [String] = []) {
        self.type = type
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.uid = uid
        self.labels = labels
    }

    var isBluetooth: Bool {
        type == .bluetoothA2DP || type == .bluetoothHFP || type == .bluetoothLE
    }

    static let iconChoiceChanged = Notification.Name("MeowX.outputIconChoiceChanged")

    static func configurablePort(in outputs: [Self]) -> Self? {
        guard outputs.count == 1, let port = outputs.first,
              port.isBluetooth, !port.uid.isEmpty, !port.name.isEmpty else { return nil }
        return port
    }

    // Keep the fallback separate from hardware detection. Do not copy an
    // editable device name to preferences or reuse it as a device identifier.
    private var choiceKey: String? {
        cacheKey.map { $0 + ".pro3Fallback" }
    }

    func usesPro3Fallback(defaults: UserDefaults = .standard) -> Bool {
        guard let choiceKey else { return false }
        return defaults.bool(forKey: choiceKey)
    }

    @discardableResult
    func setPro3Fallback(_ selected: Bool, outputs: [Self] = AudioOutputPort.current,
                         defaults: UserDefaults = .standard) -> Bool {
        // A route change can arrive while the system's picker is on screen.
        guard let current = Self.configurablePort(in: outputs),
              current.uid == uid, let choiceKey else { return false }
        if selected { defaults.set(true, forKey: choiceKey) }
        else { defaults.removeObject(forKey: choiceKey) }
        NotificationCenter.default.post(name: Self.iconChoiceChanged, object: nil)
        return true
    }

    // Only store a verified symbol under the digest of the audio port identifier.
    // The original display name, UID and raw device information stay out of preferences.
    private var cacheKey: String? {
        guard isBluetooth, !uid.isEmpty else { return nil }
        let digest = Data(SHA256.hash(data: Data(uid.utf8))).base64EncodedString()
        return "audio.output.hardware.v2." + digest
    }

    func cachedSymbol(defaults: UserDefaults = .standard) -> String? {
        guard let cacheKey, let saved = defaults.string(forKey: cacheKey),
              saved == Self.pro3Symbol || UIImage(systemName: saved) != nil else { return nil }
        return saved
    }

    @discardableResult
    func recordModel(_ model: String, defaults: UserDefaults = .standard) -> String? {
        guard let symbol = Self.recognizedSymbol(model) else { return nil }
        if let cacheKey, defaults.string(forKey: cacheKey) != symbol {
            defaults.set(symbol, forKey: cacheKey)
        }
        return symbol
    }

    func deviceSymbol(defaults: UserDefaults = .standard) -> String? {
        if type == .carAudio { return "car.fill" }
        if type == .HDMI || type == .displayPort { return "display" }
        // An explicit correction also covers an old family-only cache entry.
        // Returning to Automatic restores hardware detection, including its cache.
        if usesPro3Fallback(defaults: defaults) { return Self.pro3Symbol }
        if let symbol = cachedSymbol(defaults: defaults) { return symbol }
        // Channel labels and the user-editable port name are hints, not hardware IDs.
        for label in labels + [name] {
            if let symbol = Self.recognizedSymbol(label) { return symbol }
        }
        switch type {
        case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return "headphones"
        case .usbAudio: return "cable.connector"
        default: return nil
        }
    }

    // Match the more specific models before their product families. Keep aliases
    // for renamed SF Symbols and use only glyphs available on the running OS.
    private static let matches: [(terms: [String], symbols: [String])] = [
        (["airpodspro3", "airpodspro1,3", "airpodsprogen3", "airpodspro第3代", "airpodspro第三代",
          "a3063", "a3064", "a3065"], [pro3Symbol]),
        (["airpodspro", "a3047", "a3048", "a3049", "a2931", "a2699", "a2698", "a2084", "a2083"],
         ["airpods.pro.gen1", "airpodspro", "airpods.pro"]),
        (["airpodsmax", "a3454", "a3184", "a2096"], ["airpodsmax", "airpods.max"]),
        (["airpods4", "airpods1,4", "airpods1,5", "airpods第4代", "a3056", "a3055", "a3057", "a3053", "a3050", "a3054"],
         ["airpods.gen4", "airpods"]),
        (["airpods3,7", "airpods3,8"], ["airpods"]),
        (["airpods3", "airpods1,3", "airpods第3代", "a2565", "a2564"], ["airpods.gen3", "airpods"]),
        (["airpods", "a2032", "a2031", "a1523", "a1722", "a3531", "a3532", "a3533",
          "a3439", "a3440", "a3441"], ["airpods"]),
        (["earpods"], ["earpods"]),
        (["powerbeatspro2,1"], ["beats.powerbeatspro", "beats.powerbeats.pro"]),
        (["powerbeatspro2", "powerb3,1", "a3157", "a3158", "a3159"], ["beats.powerbeats.pro.2", "beats.powerbeatspro"]),
        (["powerbeatspro", "a2047", "a2048", "a2453", "a2454"], ["beats.powerbeatspro", "beats.powerbeats.pro"]),
        (["beatsfitpro", "a2576", "a2577", "a2578", "powerbeatsfit"], ["beats.fitpro", "beats.fit.pro"]),
        (["powerbeats", "a1747", "a2015"], ["beats.powerbeats", "beats.powerbeats3"]),
        (["beatssolobuds", "a3150", "a3151", "a3153"], ["beats.solobuds", "earbuds"]),
        (["beatsstudiobudsplus", "beatsstudiobuds1,2", "a2871", "a2872", "a2952"], ["beats.studiobudsplus", "beats.studiobuds.plus"]),
        (["beatsstudiobuds", "a2512", "a2513", "a2514"], ["beats.studiobuds"]),
        (["beatsflex", "a2295", "a1763", "beatsx"], ["beats.earphones"]),
        (["beatspill"], ["beats.pill", "hifispeaker"]),
        (["beatsstudio", "a1796", "a1881", "a3140", "a1914", "a2924", "a3577", "beatssolo", "beatsheadphones"], ["beats.headphones"]),
        (["homepodmini"], ["homepodmini", "homepod.mini"]),
        (["homepod"], ["homepod"]),
        (["appletv"], ["appletv"]),
        (["carplay"], ["car.fill"]),
        (["speaker", "音箱", "音响", "jblflip", "jblcharge"], ["hifispeaker"]),
        (["骨传导", "shokzopenrun", "shokzopenswim"], ["earbuds.bone.conduction", "headphones"]),
        (["galaxybuds", "pixelbuds", "wf1000x", "linkbuds", "jabraelite", "quietcomfortearbuds"],
         ["earbuds.stemless", "earbuds", "headphones"]),
        (["earbuds", "buds", "入耳", "tws", "蓝牙耳塞"], ["earbuds.in.ear", "earbuds", "headphones"]),
        (["wh1000x", "头戴", "overear", "quietcomfort", "boseqc"], ["headphones.over.ear", "headphones"])
    ]

    static func recognizedSymbol(_ label: String) -> String? {
        let normalized = label.lowercased().replacingOccurrences(of: "+", with: "plus")
        let tokens = normalized.split { !$0.isNumber && !$0.isLetter }
        let text = tokens.joined(separator: "")
        guard !text.isEmpty else { return nil }
        func matchesTerm(_ term: String) -> Bool {
            // Preserve the model identifier separator and require whole A-numbers.
            if term.contains(",") { return normalized == term }
            if term.count == 5, term.first == "a", term.last?.isNumber == true {
                return tokens.contains(Substring(term))
            }
            guard let range = text.range(of: term) else { return false }
            return term.last?.isNumber != true || text[range.upperBound...].first?.isNumber != true
        }
        for match in matches where match.terms.contains(where: matchesTerm) {
            // The third-generation outline also has a local drawing on older systems.
            return match.symbols.first { $0 == pro3Symbol || UIImage(systemName: $0) != nil }
        }
        return nil
    }
}
