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
    private static let originalGroup = "group.\(packageName)"

    // A provisioning profile lists possible groups, not proof that the current
    // executable can write to them. Test the actual storage before using it.
    private static let storage: (group: String, directory: URL, shared: Bool) = {
        let fm = FileManager.default
        let candidates = [originalGroup] + provisionedGroups().sorted().filter { $0 != originalGroup }
        for group in candidates {
            guard let container = fm.containerURL(forSecurityApplicationGroupIdentifier: group) else {
                continue
            }
            let directory: URL
            if group == originalGroup {
                directory = container
            } else {
                let id = Bundle.main.bundleIdentifier ?? packageName
                let suffix = ".HiddifyPacketTunnel"
                let host = id.hasSuffix(suffix) ? String(id.dropLast(suffix.count)) : id
                directory = container.appendingPathComponent("ChainVPN-\(host)", isDirectory: true)
            }
            if prepareAndProbe(directory) {
                return (group, directory, true)
            }
            NSLog("ChainVPN: App Group storage is not writable")
        }

        // Only the UI may use private storage. Both VPN startup paths still
        // reject a missing writable shared container.
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        let local = support.appendingPathComponent("ChainVPN-Local", isDirectory: true)
        if !prepareAndProbe(local) {
            NSLog("ChainVPN: private storage is not writable")
        }
        return (originalGroup, local, false)
    }()

    static var groupName: String { storage.group }
    static var sharedDirectory: URL { storage.directory }
    static var hasSharedContainer: Bool { storage.shared }

    // Test creation, writing, reading and deleting a unique file, not just
    // containerURL or isWritableFile. Never overwrite user data.
    private static func prepareAndProbe(_ base: URL) -> Bool {
        let fm = FileManager.default
        let library = base.appendingPathComponent("Library", isDirectory: true)
        let working = library.appendingPathComponent("Application Support/Working", isDirectory: true)
        let cache = library.appendingPathComponent("Caches", isDirectory: true)
        do {
            for directory in [base, working, cache] {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                let probe = directory.appendingPathComponent(".chainvpn-probe-\(UUID().uuidString)")
                defer { try? fm.removeItem(at: probe) }
                let bytes = Data([0x43, 0x56])
                try bytes.write(to: probe, options: .withoutOverwriting)
                guard try Data(contentsOf: probe) == bytes else { return false }
                try fm.removeItem(at: probe)
            }
            return true
        } catch {
            return false
        }
    }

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

    static var sharedContainerError: NSError {
        NSError(domain: "ChainVPN.AppGroup", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "The VPN requires a writable App Group shared by the app and the packet tunnel. Re-sign both with matching provisioning profiles."
        ])
    }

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
