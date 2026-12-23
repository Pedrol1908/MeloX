import AVFoundation
import CryptoKit
import UIKit

/// An active output only. Neither discovery nor microphone access is needed.
struct AudioOutputPort {
    static let pro3Symbol = "airpods.pro.gen3"

    let type: AVAudioSession.Port
    let name: String
    private let uid: String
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

    private var isBluetooth: Bool {
        type == .bluetoothA2DP || type == .bluetoothHFP || type == .bluetoothLE
    }

    // An optional local build resource associates a renamed port with a known model.
    // Only a digest of the name is needed. Standard builds have no preset aliases.
    private static let models: [String: String] = {
        guard let url = Bundle.main.url(forResource: "AudioOutputModels", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let models = try? PropertyListDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return models
    }()

    private static func digest(_ text: String) -> String {
        Data(SHA256.hash(data: Data(text.precomposedStringWithCanonicalMapping.utf8))).base64EncodedString()
    }

    func deviceSymbol(defaults: UserDefaults = .standard) -> String? {
        if type == .carAudio { return "car.fill" }
        // A Bluetooth port can keep its identity after a rename. Only cache a
        // recognized symbol, never the device name, port UID or a generic guess.
        let key = isBluetooth && !uid.isEmpty ? "audio.output.symbol.v1." + Self.digest(uid) : nil
        let alias = isBluetooth && !Self.models.isEmpty ? Self.models[Self.digest(name)] : nil
        let hints = [alias].compactMap { $0 } + [name] + labels
        for hint in hints {
            if let symbol = Self.recognizedSymbol(hint) {
                if let key, defaults.string(forKey: key) != symbol { defaults.set(symbol, forKey: key) }
                return symbol
            }
        }
        if let key, let saved = defaults.string(forKey: key),
           saved == Self.pro3Symbol || UIImage(systemName: saved) != nil {
            return saved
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
        (["airpodspro3", "airpodsprogen3", "airpodspro第3代", "airpodspro第三代",
          "a3063", "a3064", "a3065"], [pro3Symbol]),
        (["airpodspro", "a3047", "a3048", "a3049", "a2931", "a2699", "a2698", "a2084", "a2083"],
         ["airpods.pro.gen1", "airpodspro", "airpods.pro"]),
        (["airpodsmax", "a3454", "a3184", "a2096"], ["airpodsmax", "airpods.max"]),
        (["airpods4", "airpods第4代", "a3056", "a3055", "a3057", "a3053", "a3050", "a3054"],
         ["airpods.gen4", "airpods"]),
        (["airpods3", "airpods第3代", "a2565", "a2564"], ["airpods.gen3", "airpods"]),
        (["airpods", "a2032", "a2031", "a1523", "a1722", "a3531", "a3532", "a3533",
          "a3439", "a3440", "a3441"], ["airpods"]),
        (["earpods"], ["earpods"]),
        (["powerbeatspro2"], ["beats.powerbeats.pro.2", "beats.powerbeatspro"]),
        (["powerbeatspro"], ["beats.powerbeatspro", "beats.powerbeats.pro"]),
        (["beatsfitpro", "powerbeatsfit"], ["beats.fitpro", "beats.fit.pro"]),
        (["powerbeats"], ["beats.powerbeats", "beats.powerbeats3"]),
        (["beatssolobuds"], ["beats.solobuds", "earbuds"]),
        (["beatsstudiobudsplus"], ["beats.studiobudsplus", "beats.studiobuds.plus"]),
        (["beatsstudiobuds"], ["beats.studiobuds"]),
        (["beatsflex", "beatsx"], ["beats.earphones"]),
        (["beatspill"], ["beats.pill", "hifispeaker"]),
        (["beatsstudio", "beatssolo", "beatsheadphones"], ["beats.headphones"]),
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

    private static func recognizedSymbol(_ label: String) -> String? {
        let normalized = label.lowercased().replacingOccurrences(of: "+", with: "plus")
        let text = normalized.filter { $0.isNumber || $0.isLetter }
        guard !text.isEmpty else { return nil }
        for match in matches where match.terms.contains(where: { text.contains($0) }) {
            // The third-generation outline also has a local drawing on older systems.
            return match.symbols.first { $0 == pro3Symbol || UIImage(systemName: $0) != nil }
        }
        return nil
    }
}
