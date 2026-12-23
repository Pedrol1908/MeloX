import Foundation

struct MusicDeepLink: Equatable {
    enum Resource: String {
        case song, playlist, album, artist
    }

    let resource: Resource
    let id: Int

    init?(_ url: URL) {
        #if os(iOS)
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        let schemes = types?.first?["CFBundleURLSchemes"] as? [String] ?? ["melox"]
        guard let scheme = url.scheme?.lowercased(), schemes.contains(scheme) else { return nil }
        #else
        guard url.scheme?.lowercased() == "melox" else { return nil }
        #endif
        guard let resource = Resource(rawValue: url.host?.lowercased() ?? ""),
              url.pathComponents.count == 2,
              let id = Int(url.lastPathComponent), id > 0 else { return nil }
        self.resource = resource
        self.id = id
    }
}
