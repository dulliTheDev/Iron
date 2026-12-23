import Foundation

extension FileManager {
    // SideStore normally adds the team suffix to the host ID and the app group.
    // Extension IDs contain the extension name too, so use the enclosing app.
    static func ironGroupCandidates(hostID: String?) -> [String] {
        let original = "com.kabouzeid.Iron"
        let group = "group." + original
        guard let hostID = hostID, hostID.hasPrefix(original + ".") else { return [group] }
        return [group, "group." + hostID]
    }

    private static let storage: (directory: URL, groupID: String?) = {
        let manager = FileManager.default
        let bundle = Bundle.main
        let host = bundle.bundleURL.pathExtension == "appex"
            ? Bundle(url: bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent())
            : bundle
        let local = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return manager.ironStorage(hostID: host?.bundleIdentifier, local: local) {
            manager.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    }()

    func ironStorage(hostID: String?, local: URL, resolve: (String) -> URL?) -> (directory: URL, groupID: String?) {
        for id in Self.ironGroupCandidates(hostID: hostID) {
            guard let root = resolve(id) else { continue }
            let directory = root.appendingPathComponent("Library/Application Support", isDirectory: true)
            do {
                try createDirectory(at: directory, withIntermediateDirectories: true)
                return (directory, id)
            } catch {
                NSLog("Iron: shared Application Support unavailable: %@", error.localizedDescription)
            }
        }

        // Match the local paths recognized by the existing migration routines.
        do {
            try createDirectory(at: local, withIntermediateDirectories: true)
        } catch {
            NSLog("Iron: local Application Support unavailable: %@", error.localizedDescription)
        }
        return (local, nil)
    }

    static var appGroupIdentifier: String? { storage.groupID }
    var appGroupContainerApplicationSupportURL: URL { Self.storage.directory }
}
