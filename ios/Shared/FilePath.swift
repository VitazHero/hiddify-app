//
//  FilePath.swift
//  SingBoxPacketTunnel
//
//  Created by GFWFighter on 7/25/1402 AP.
//

import Foundation

public enum FilePath {
    public static let packageName = {
        Bundle.main.infoDictionary?["BASE_BUNDLE_IDENTIFIER"] as? String ?? "unknown"
    }()
}

public extension FilePath {
    // The standard App Group remains preferred. For this sideload build, discover
    // the groups from the installed provisioning profile and let iOS verify
    // access to each candidate. The profile is not bundled by our CI.
    static let groupName: String = {
        let original = "group.\(packageName)"
        let fm = FileManager.default
        if fm.containerURL(forSecurityApplicationGroupIdentifier: original) != nil {
            return original
        }
        let candidates = provisionedGroups().sorted()
        if let available = candidates.first(where: {
            fm.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }) {
            return available
        }
        return original
    }()

    private static func provisionedGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil
              ),
              let root = plist as? [String: Any],
              let entitlements = root["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups.filter { $0.hasPrefix("group.") }
    }

    private static let defaultSharedDirectory: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: FilePath.groupName)

    static var hasSharedContainer: Bool { defaultSharedDirectory != nil }

    static var sharedContainerError: NSError {
        NSError(domain: "ChainVPN.AppGroup", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "The VPN requires App Groups (\(groupName)) for both the app and the packet tunnel. Re-sign with matching provisioning profiles."
        ])
    }

    // Private storage lets the app open for diagnostics if signing lacks the
    // App Group. VPN startup is forbidden with this fallback.
    static let sharedDirectory: URL = {
        if let shared = defaultSharedDirectory {
            // Signing services can reuse groups across apps. Keep our files in
            // a separate directory, and derive the same host ID in the extension.
            if groupName != "group.\(packageName)" {
                let id = Bundle.main.bundleIdentifier ?? packageName
                let suffix = ".HiddifyPacketTunnel"
                let host = id.hasSuffix(suffix) ? String(id.dropLast(suffix.count)) : id
                return shared.appendingPathComponent("ChainVPN-\(host)", isDirectory: true)
            }
            return shared
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("ChainVPN-Local", isDirectory: true)
    }()

    static let cacheDirectory = sharedDirectory
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Caches", isDirectory: true)

    /// In Library/Application Support, which iOS keeps: it empties Library/Caches when storage runs
    /// low, and the profiles' configs in here are their only copy. With them gone, no profile could
    /// connect until the app was installed again (#2548).
    static let workingDirectory = sharedDirectory
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Application Support", isDirectory: true)
        .appendingPathComponent("Working", isDirectory: true)

    /// Where the working directory was before (#2548).
    private static let cachesWorkingDirectory = cacheDirectory.appendingPathComponent("Working", isDirectory: true)

    /// Creates the working directory, moving the old one out of Library/Caches the first time. The
    /// app and the packet tunnel both call it; whichever comes second finds the move done.
    static func prepareWorkingDirectory() {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: cachesWorkingDirectory.path) {
            if !fileManager.fileExists(atPath: workingDirectory.path) {
                try? fileManager.createDirectory(
                    at: workingDirectory.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? fileManager.moveItem(at: cachesWorkingDirectory, to: workingDirectory)
            }
            // What is still in the old directory is moved item by item: the move above can fail
            // (the other process moving it at the same time, a file in use), and the new directory
            // made below then stopped any later move, leaving the profiles in Library/Caches.
            moveRemainingItems(from: cachesWorkingDirectory, to: workingDirectory, fileManager: fileManager)
        }
        try? fileManager.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        // as in Library/Caches, not part of a device backup: it holds rule sets and caches too
        var directory = workingDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }

    /// Moves what [source] still holds into [destination], into its folders too, keeping what is
    /// there already, and removes [source] once it is empty.
    private static func moveRemainingItems(from source: URL, to destination: URL, fileManager: FileManager) {
        guard fileManager.fileExists(atPath: source.path) else { return }
        try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let items = (try? fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !fileManager.fileExists(atPath: target.path) {
                try? fileManager.moveItem(at: item, to: target)
            } else if isDirectory {
                moveRemainingItems(from: item, to: target, fileManager: fileManager)
            }
        }
        if ((try? fileManager.contentsOfDirectory(atPath: source.path)) ?? []).isEmpty {
            try? fileManager.removeItem(at: source)
        }
    }
}

public extension URL {
    var fileName: String {
        var path = relativePath
        if let index = path.lastIndex(of: "/") {
            path = String(path[path.index(index, offsetBy: 1)...])
        }
        return path
    }
}
