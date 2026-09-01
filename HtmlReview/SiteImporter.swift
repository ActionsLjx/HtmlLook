//
//  SiteImporter.swift
//  HtmlReview
//
//  Imports an HTML site (a folder or a zip archive) into the app sandbox
//  and resolves the entry HTML file for preview. Opened sites are kept in
//  Application Support so they can be reopened from the history list.
//

import Foundation
import Combine

struct ImportedSite: Identifiable {
    /// Root directory of the site inside the sandbox; WKWebView gets read
    /// access to this so relative css/js/image references resolve.
    let rootURL: URL
    /// The HTML file to load first.
    let entryURL: URL
    /// Display name shown in the preview title.
    let name: String

    var id: String { rootURL.path }
}

/// One entry in the import history.
struct SiteRecord: Identifiable, Codable {
    let id: UUID
    var name: String
    /// Entry HTML path relative to the site root, e.g. "pages/about.html".
    var entryPath: String
    var date: Date
}

final class SiteImporter: ObservableObject {

    @Published var site: ImportedSite?
    @Published var errorMessage: String?
    /// Multiple HTML files found and no index.html — the user must pick one.
    @Published var entryCandidates: [URL]?
    /// Import history, most recent first.
    @Published private(set) var history: [SiteRecord] = []

    private var stagingURL: URL?
    private var pendingRootURL: URL?

    /// Maximum number of history entries kept on disk.
    private let historyLimit = 20

    /// Persistent container holding every history site's files.
    private var storeDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SiteHistory")
    }

    private var manifestURL: URL {
        storeDirectory.appendingPathComponent("manifest.json")
    }

    private func siteRootURL(for record: SiteRecord) -> URL {
        storeDirectory
            .appendingPathComponent(record.id.uuidString)
            .appendingPathComponent("site")
    }

    init() {
        // Remove the single-slot store used by the previous version.
        let legacy = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LastImportedSite")
        try? FileManager.default.removeItem(at: legacy)
        UserDefaults.standard.removeObject(forKey: "lastSite.name")
        UserDefaults.standard.removeObject(forKey: "lastSite.entryPath")

        history = loadHistory()
    }

    // MARK: - Import

    /// Copies a picked folder into the sandbox and resolves its entry file.
    func importFolder(_ url: URL) {
        prepareImport(from: url) { staging in
            // copyItem requires the destination to not exist yet, so copy the
            // folder *into* the staging directory under its original name.
            let destination = staging.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: destination)
            return destination
        }
    }

    /// Unzips a picked archive into the sandbox and resolves its entry file.
    func importArchive(_ url: URL) {
        prepareImport(from: url) { staging in
            try WebArchive.unzip(zipURL: url, to: staging)
            // Archives often wrap the site in a single top-level folder.
            let topLevel = try FileManager.default.contentsOfDirectory(
                at: staging,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])
            if topLevel.count == 1,
               (try topLevel[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                return topLevel[0]
            }
            return staging
        }
    }

    /// Called when the user picks an entry file from `entryCandidates`.
    func chooseEntry(_ url: URL) {
        guard let root = pendingRootURL else { return }
        pendingRootURL = nil
        entryCandidates = nil
        finalize(rootURL: root, entryURL: url)
    }

    /// Discards the pending import when the user cancels entry selection.
    func cancelEntrySelection() {
        cleanupStaging()
        pendingRootURL = nil
        entryCandidates = nil
    }

    // MARK: - History

    /// Opens a site from the history list.
    func open(_ record: SiteRecord) {
        let root = siteRootURL(for: record)
        let entry = root.appendingPathComponent(record.entryPath)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: entry.path,
                                             isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            errorMessage = "「\(record.name)」的文件已不存在，无法打开"
            delete(record)
            return
        }
        site = ImportedSite(rootURL: root, entryURL: entry, name: record.name)
    }

    /// Deletes one history record and its files.
    func delete(_ record: SiteRecord) {
        try? FileManager.default.removeItem(
            at: storeDirectory.appendingPathComponent(record.id.uuidString))
        history.removeAll { $0.id == record.id }
        saveHistory()
    }

    /// Deletes history records by index (used by swipe-to-delete).
    func delete(at offsets: IndexSet) {
        let targets = offsets.map { history[$0] }
        for record in targets {
            try? FileManager.default.removeItem(
                at: storeDirectory.appendingPathComponent(record.id.uuidString))
            history.removeAll { $0.id == record.id }
        }
        saveHistory()
    }

    // MARK: - Private

    private func prepareImport(from sourceURL: URL,
                               stage: (URL) throws -> URL) {
        errorMessage = nil
        entryCandidates = nil
        site = nil
        pendingRootURL = nil

        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { sourceURL.stopAccessingSecurityScopedResource() }
        }

        do {
            cleanupStaging()
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent("ImportedSites")
                .appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: staging,
                                                    withIntermediateDirectories: true)
            stagingURL = staging
            let root = try stage(staging)
            resolveEntry(in: root)
        } catch {
            cleanupStaging()
            errorMessage = error.localizedDescription
        }
    }

    private func resolveEntry(in rootURL: URL) {
        // Prefer index.html / index.htm at the root (case-insensitive).
        if let topLevel = try? FileManager.default.contentsOfDirectory(
            at: rootURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]),
           let index = topLevel.first(where: {
               let name = $0.lastPathComponent.lowercased()
               return name == "index.html" || name == "index.htm"
           }) {
            finalize(rootURL: rootURL, entryURL: index)
            return
        }

        // Otherwise collect every html file recursively.
        var candidates: [URL] = []
        if let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                if ext == "html" || ext == "htm" {
                    candidates.append(fileURL)
                }
            }
        }
        candidates.sort { $0.path < $1.path }

        switch candidates.count {
        case 0:
            cleanupStaging()
            errorMessage = "目录中没有找到 HTML 文件"
        case 1:
            finalize(rootURL: rootURL, entryURL: candidates[0])
        default:
            pendingRootURL = rootURL
            entryCandidates = candidates
        }
    }

    /// Moves the staged site into the history store, records it, and presents
    /// it for preview. If persistence fails the preview still works from the
    /// temporary staging directory.
    private func finalize(rootURL: URL, entryURL: URL) {
        let name = rootURL.lastPathComponent
        let fm = FileManager.default
        let record = SiteRecord(id: UUID(),
                                name: name,
                                entryPath: relativePath(of: entryURL, within: rootURL),
                                date: Date())
        let persistentRoot = siteRootURL(for: record)

        do {
            // copyItem does not create intermediate directories, so make the
            // per-record folder first.
            try fm.createDirectory(at: persistentRoot.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try fm.copyItem(at: rootURL, to: persistentRoot)
            cleanupStaging()

            // Re-importing a site with the same name replaces the old entry.
            if let existing = history.first(where: { $0.name == name }) {
                delete(existing)
            }
            history.insert(record, at: 0)
            while history.count > historyLimit {
                let removed = history.removeLast()
                try? fm.removeItem(
                    at: storeDirectory.appendingPathComponent(removed.id.uuidString))
            }
            saveHistory()

            site = ImportedSite(rootURL: persistentRoot,
                                entryURL: persistentRoot.appendingPathComponent(record.entryPath),
                                name: name)
        } catch {
            // Preview from the staging directory without persistence.
            site = ImportedSite(rootURL: rootURL, entryURL: entryURL, name: name)
        }
    }

    private func loadHistory() -> [SiteRecord] {
        guard let data = try? Data(contentsOf: manifestURL),
              let records = try? JSONDecoder().decode([SiteRecord].self, from: data) else {
            return []
        }
        // Drop records whose files are gone.
        let fm = FileManager.default
        return records.filter { record in
            let entry = siteRootURL(for: record).appendingPathComponent(record.entryPath)
            return fm.fileExists(atPath: entry.path)
        }
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? FileManager.default.createDirectory(at: storeDirectory,
                                                 withIntermediateDirectories: true)
        try? data.write(to: manifestURL, options: .atomic)
    }

    /// Path of `url` relative to `root`, e.g. "pages/about.html".
    private func relativePath(of url: URL, within root: URL) -> String {
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        if url.path.hasPrefix(rootPath) {
            return String(url.path.dropFirst(rootPath.count))
        }
        return url.lastPathComponent
    }

    private func cleanupStaging() {
        if let staging = stagingURL {
            try? FileManager.default.removeItem(at: staging)
            stagingURL = nil
        }
    }

    /// Relative path of an entry candidate, for display in the picker list.
    func displayPath(for url: URL) -> String {
        guard let root = pendingRootURL ?? site?.rootURL else { return url.lastPathComponent }
        return relativePath(of: url, within: root)
    }
}
