//
//  BackupFileStore.swift
//  Iron
//
//  Created by Karim Abou Zeid on 28.10.19.
//  Copyright © 2019 Karim Abou Zeid Software. All rights reserved.
//

import Foundation
import UIKit
import CoreData
import WorkoutDataKit

final class BackupFileStore: ObservableObject {
    static let shared = BackupFileStore()
    private static let bookmarkKey = "steel.backupFolder"
    private static let failureKey = "steel.lastBackupFailure"
    private let queue = DispatchQueue(label: "steel.backup.files", qos: .utility)

    struct BackupFile: Identifiable {
        let url: URL
        let creationDate: Date
        let fileSize: Int
        let deviceName: String
        var id: URL { url }
    }

    @Published private(set) var backups = [BackupFile]()
    @Published private(set) var folderName = UserDefaults.standard.string(forKey: "steel.backupFolderName")
    @Published private(set) var accessError: String?
    @Published private(set) var lastFailure = UserDefaults.standard.string(forKey: BackupFileStore.failureKey)
    @Published private(set) var saving = false
    var lastBackup: BackupFile? { backups.first }
    private var generation = 0

    private enum FolderError: LocalizedError {
        case chooseAgain, noContainer, unavailable
        var errorDescription: String? {
            switch self {
            case .chooseAgain: return "Access to the backup folder expired. Choose the folder again in Files."
            case .noContainer: return "Steel cannot access its iCloud container. Choose a folder in iCloud Drive using Files."
            case .unavailable: return "The selected backup is unavailable. Check Files and try again."
            }
        }
    }

    func choose(_ folder: URL?) throws {
        if let folder = folder {
            guard folder.startAccessingSecurityScopedResource() else { throw FolderError.chooseAgain }
            defer { folder.stopAccessingSecurityScopedResource() }
            let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        }
        folderName = folder?.lastPathComponent
        UserDefaults.standard.set(folderName, forKey: "steel.backupFolderName")
        backups = []
        saveFailure(nil)
        accessError = nil
        fetchBackups()
    }

    // Reopen the user grant for the entire operation, including coordinated reads.
    // Never silently redirect a failed Files backup to another destination.
    private static func withFolder<T>(_ bookmark: Data?, perform: (URL) throws -> T) throws -> T {
        let manager = FileManager.default
        if let bookmark = bookmark {
            var stale = false
            guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [],
                                        relativeTo: nil, bookmarkDataIsStale: &stale),
                  folder.startAccessingSecurityScopedResource() else { throw FolderError.chooseAgain }
            defer { folder.stopAccessingSecurityScopedResource() }
            if stale, let refreshed = try? folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil),
               UserDefaults.standard.data(forKey: bookmarkKey) == bookmark {
                UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
            }
            return try perform(folder.appendingPathComponent("Steel Backups", isDirectory: true))
        }
        guard let container = manager.url(forUbiquityContainerIdentifier: nil) else { throw FolderError.noContainer }
        return try perform(container.appendingPathComponent("Documents/Backups", isDirectory: true))
    }

    private func access<T>(_ operation: @escaping (URL) throws -> T, completion: @escaping (Result<T, Error>) -> Void) {
        let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey)
        queue.async {
            let result = Result { try Self.withFolder(bookmark, perform: operation) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func list(in root: URL) throws -> [BackupFile] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: root.path) else { return [] }
        var files = [BackupFile]()
        for device in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) {
            let info = try device.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { continue }
            for item in try manager.contentsOfDirectory(at: device, includingPropertiesForKeys: nil) {
                let placeholder = item.lastPathComponent.hasPrefix(".") && item.lastPathComponent.hasSuffix(".ironbackup.icloud")
                guard placeholder || item.pathExtension.lowercased() == "ironbackup" else { continue }
                let values = try item.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey, .fileSizeKey])
                guard values.isDirectory != true, values.isSymbolicLink != true else { continue }
                let url = placeholder ? device.appendingPathComponent(String(item.deletingPathExtension().lastPathComponent.dropFirst())) : item
                files.append(BackupFile(url: url, creationDate: values.contentModificationDate ?? .distantPast,
                                        fileSize: values.fileSize ?? 0, deviceName: device.lastPathComponent))
            }
        }
        return files.sorted { $0.creationDate > $1.creationDate }
    }

    func fetchBackups() {
        generation += 1
        let request = generation
        access({ try Self.list(in: $0) }) { result in
            guard self.generation == request else { return }
            switch result {
            case .success(let files):
                self.backups = files
                self.accessError = nil
            case .failure(let error):
                self.backups = []
                self.accessError = error.localizedDescription
            }
        }
    }

    func read(_ file: BackupFile, completion: @escaping (Result<Data, Error>) -> Void) {
        access({ root -> Data in
            guard file.url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else { throw FolderError.unavailable }
            var error: NSError?
            var result: Result<Data, Error>?
            NSFileCoordinator().coordinate(readingItemAt: file.url, options: [], error: &error) { url in
                result = Result { try Data(contentsOf: url) }
            }
            if let error = error { throw error }
            guard let result = result else { throw FolderError.unavailable }
            return try result.get()
        }, completion: completion)
    }

    func delete(_ files: [BackupFile]) {
        access({ root in
            for file in files {
                guard file.url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else { throw FolderError.unavailable }
                var error: NSError?
                var deletion: Result<Void, Error>?
                NSFileCoordinator().coordinate(writingItemAt: file.url, options: .forDeleting, error: &error) { url in
                    deletion = Result { try FileManager.default.removeItem(at: url) }
                }
                if let error = error { throw error }
                guard let deletion = deletion else { throw FolderError.unavailable }
                try deletion.get()
            }
        }) { result in
            self.fetchBackups()
            if case .failure(let error) = result { self.saveFailure(error.localizedDescription) }
        }
    }

    private func saveFailure(_ message: String?) {
        lastFailure = message
        UserDefaults.standard.set(message, forKey: Self.failureKey)
    }

    static func write(_ data: Data, in root: URL, device: String, date: Date = Date()) throws {
        let directory = root.appendingPathComponent(device, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let file = directory.appendingPathComponent(formatter.string(from: date) + ".ironbackup")
        var error: NSError?
        var write: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &error) { url in
            write = Result { try data.write(to: url, options: .atomic) }
        }
        if let error = error { throw error }
        guard let write = write else { throw FolderError.unavailable }
        try write.get()
    }

    func create(context: NSManagedObjectContext, exercises: ExerciseStore, completion: @escaping () -> Void = {}) {
        guard !saving else { completion(); return }
        saving = true
        let device = UIDevice.current.name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.illegalCharacters)).joined()
        var safeName = ["", ".", ".."].contains(device) || device.hasPrefix(".") ? "iPhone" : device
        // New iOS versions often return the same generic name for every phone.
        // Keep separate daily files if multiple installs share a Files folder.
        if folderName != nil {
            let key = "steel.backupDevice"
            let suffix = UserDefaults.standard.string(forKey: key) ?? String(UUID().uuidString.prefix(8))
            UserDefaults.standard.set(suffix, forKey: key)
            safeName += " " + suffix
        }
        let directoryName = safeName
        access({ root in
            let data = try context.performAndWait { context in
                try IronBackup.createBackupData(managedObjectContext: context, exerciseStore: exercises)
            }
            try Self.write(data, in: root, device: directoryName)
        }) { result in
            self.saving = false
            switch result {
            case .success:
                self.saveFailure(nil)
                self.fetchBackups()
            case .failure(let error):
                self.saveFailure(error.localizedDescription)
            }
            completion()
        }
    }
}

// MARK: - Formatters
extension BackupFileStore.BackupFile {
    static let dateFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        dateFormatter.doesRelativeDateFormatting = true
        return dateFormatter
    }()
    
    static let byteCountFormatter: ByteCountFormatter = {
        ByteCountFormatter()
    }()
}
