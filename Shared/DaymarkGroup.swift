import Foundation

enum DaymarkGroup {
    static let standalone = Bundle.main.object(forInfoDictionaryKey: "DaymarkStandalone") as? Bool == true
    static let configuredID: String = {
        let id = Bundle.main.object(forInfoDictionaryKey: "DaymarkAppGroup") as? String
        if let id, id.hasPrefix("group.") { return id }
        return "group.com.daymark.app"
    }()

    // Some signing tools replace all three bundle identifiers and register
    // group.<new app identifier>. Only use a container authorized by iOS.
    static let shared: (id: String, url: URL?) = {
        if standalone { return (configuredID, nil) }
        var appID = Bundle.main.bundleIdentifier ?? ""
        for suffix in [".widgets", ".share"] where appID.hasSuffix(suffix) && Bundle.main.bundleURL.pathExtension == "appex" {
            appID.removeLast(suffix.count)
            break
        }
        var candidates = [configuredID]
        if !appID.isEmpty && "group." + appID != configuredID { candidates.append("group." + appID) }
        for id in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                return (id, url)
            }
        }
        return (configuredID, nil)
    }()
}
