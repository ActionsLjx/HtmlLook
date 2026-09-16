//
//  SiteImporter.swift
//  HtmlReview
//
//  Imports an HTML site (a folder, a zip archive, or a single HTML file)
//  and resolves the entry HTML file for preview. Folder and single-file
//  imports are persisted as security-scoped bookmarks so history entries
//  always read the original, up-to-date content; ZIP imports have no
//  stable source, so their unzipped content is kept in Application
//  Support instead.
//

import Foundation
import Combine

struct ImportedSite: Identifiable {
    /// Root directory of the site; WKWebView gets read access to this so
    /// relative css/js/image references resolve. For bookmarked sites this
    /// is the original folder, accessed under a security scope.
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
    /// Security-scoped bookmark of the original folder. Present for folder
    /// imports; nil for ZIP imports, which keep a sandboxed copy instead.
    var bookmark: Data?
}

final class SiteImporter: ObservableObject {

    @Published var site: ImportedSite? {
        didSet {
            // Closing the preview releases the security scope, if any.
            if site == nil { stopScope() }
        }
    }
    @Published var errorMessage: String?
    /// Multiple HTML files found and no index.html — the user must pick one.
    @Published var entryCandidates: [URL]?
    /// Import history, most recent first.
    @Published private(set) var history: [SiteRecord] = []

    private var stagingURL: URL?
    private var pendingRootURL: URL?
    /// How the in-progress import should be persisted.
    private var pendingMode: ImportMode = .sandboxCopy
    /// Folder currently held open via a security scope (bookmarked sites).
    private var activeScopeURL: URL?

    private enum ImportMode {
        /// Persist a security-scoped bookmark of the original folder.
        case bookmark
        /// Copy the site into the history store (ZIP imports, or the
        /// fallback when bookmark creation fails).
        case sandboxCopy
    }

    /// Maximum number of history entries kept on disk.
    private let historyLimit = 20

    /// Persistent container holding every ZIP-imported site's files.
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

    /// Resolves the entry file directly in the picked folder. The site is
    /// persisted as a security-scoped bookmark instead of a sandbox copy,
    /// so reopening it later always shows the original directory's latest
    /// content.
    func importFolder(_ url: URL) {
        errorMessage = nil
        entryCandidates = nil
        site = nil
        pendingRootURL = nil
        stopScope()

        // The scope stays active through entry selection and preview.
        beginScope(url)
        pendingMode = .bookmark
        resolveEntry(in: url)
    }

    /// Unzips a picked archive into the sandbox and resolves its entry file.
    func importArchive(_ url: URL) {
        pendingMode = .sandboxCopy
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

    /// Imports a single HTML file. The file itself is persisted as a
    /// security-scoped bookmark so history entries reopen the original.
    /// The security scope covers only the file, so the file itself is also
    /// the web view's read-access root — pointing it at the parent directory
    /// would leave the WebContent process without any access and render a
    /// blank page. To preview a page with external assets, import its
    /// folder instead.
    func importFile(_ url: URL) {
        errorMessage = nil
        entryCandidates = nil
        site = nil
        pendingRootURL = nil
        stopScope()

        let ext = url.pathExtension.lowercased()
        guard ext == "html" || ext == "htm" else {
            errorMessage = "请选择 HTML 文件"
            return
        }

        // The scope stays active for the lifetime of the preview.
        beginScope(url)

        let name = url.deletingPathExtension().lastPathComponent

        if let bookmark = try? url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil) {
            let record = SiteRecord(id: UUID(), name: name,
                                    entryPath: url.lastPathComponent,
                                    date: Date(), bookmark: bookmark)
            // Re-importing a file with the same name replaces the old entry.
            if let existing = history.first(where: { $0.name == name }) {
                delete(existing)
            }
            history.insert(record, at: 0)
            trimHistory()
            saveHistory()
            site = ImportedSite(rootURL: url, entryURL: url, name: name)
            return
        }

        // Bookmark creation failed: copy the file into the history store.
        // If persistence fails the preview still works from the source.
        let fm = FileManager.default
        let record = SiteRecord(id: UUID(), name: name,
                                entryPath: url.lastPathComponent,
                                date: Date(), bookmark: nil)
        let persistentRoot = siteRootURL(for: record)
        do {
            try fm.createDirectory(at: persistentRoot,
                                   withIntermediateDirectories: true)
            try fm.copyItem(at: url,
                            to: persistentRoot.appendingPathComponent(record.entryPath))
            if let existing = history.first(where: { $0.name == name }) {
                delete(existing)
            }
            history.insert(record, at: 0)
            trimHistory()
            saveHistory()
            site = ImportedSite(rootURL: persistentRoot,
                                entryURL: persistentRoot.appendingPathComponent(record.entryPath),
                                name: name)
        } catch {
            site = ImportedSite(rootURL: url, entryURL: url, name: name)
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
        stopScope()
        pendingRootURL = nil
        entryCandidates = nil
    }

    // MARK: - History

    /// Opens a site from the history list.
    func open(_ record: SiteRecord) {
        stopScope()
        if let bookmark = record.bookmark {
            openBookmarked(record, bookmarkData: bookmark)
            return
        }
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

    /// Reopens a folder or single-file import through its security-scoped
    /// bookmark. Single-file bookmarks resolve to the file itself rather
    /// than its containing folder.
    private func openBookmarked(_ record: SiteRecord, bookmarkData: Data) {
        var isStale = false
        guard let resolved = try? URL(resolvingBookmarkData: bookmarkData,
                                      bookmarkDataIsStale: &isStale) else {
            errorMessage = "「\(record.name)」的原始位置已失效，无法打开"
            delete(record)
            return
        }

        var resolvedIsDirectory: ObjCBool = false
        let resolvedExists = FileManager.default.fileExists(
            atPath: resolved.path, isDirectory: &resolvedIsDirectory)

        // Single-file import: the bookmark points at the HTML file itself.
        if resolvedExists && !resolvedIsDirectory.boolValue {
            // Keep the scope active for the lifetime of the preview so the
            // WKWebView process retains read access to the file. The file
            // is also the read-access root — the scope covers nothing else.
            beginScope(resolved)
            refreshStaleBookmark(of: resolved, isStale: isStale, for: record)
            site = ImportedSite(rootURL: resolved,
                                entryURL: resolved,
                                name: record.name)
            return
        }

        let root = resolved
        // Keep the scope active for the lifetime of the preview so the
        // WKWebView process retains read access to the folder.
        beginScope(root)

        let entry = root.appendingPathComponent(record.entryPath)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: entry.path,
                                             isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            errorMessage = "「\(record.name)」的文件已不存在，无法打开"
            stopScope()
            delete(record)
            return
        }

        refreshStaleBookmark(of: root, isStale: isStale, for: record)

        site = ImportedSite(rootURL: root, entryURL: entry, name: record.name)
    }

    /// Refreshes a stale bookmark while the resource is accessible.
    private func refreshStaleBookmark(of url: URL, isStale: Bool,
                                      for record: SiteRecord) {
        guard isStale,
              let index = history.firstIndex(where: { $0.id == record.id }),
              let fresh = try? url.bookmarkData(
                  options: .minimalBookmark,
                  includingResourceValuesForKeys: nil,
                  relativeTo: nil) else { return }
        history[index].bookmark = fresh
        saveHistory()
    }

    /// Deletes one history record and its sandboxed files, if any.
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
            stopScope()
            errorMessage = "目录中没有找到 HTML 文件"
        case 1:
            finalize(rootURL: rootURL, entryURL: candidates[0])
        default:
            pendingRootURL = rootURL
            entryCandidates = candidates
        }
    }

    /// Persists the import according to `pendingMode` and presents it for
    /// preview. Folder imports store a security-scoped bookmark of the
    /// original folder; if bookmark creation fails the site falls back to
    /// a sandbox copy.
    private func finalize(rootURL: URL, entryURL: URL) {
        let name = rootURL.lastPathComponent
        let entryPath = relativePath(of: entryURL, within: rootURL)

        if pendingMode == .bookmark,
           let bookmark = try? rootURL.bookmarkData(
               options: .minimalBookmark,
               includingResourceValuesForKeys: nil,
               relativeTo: nil) {
            let record = SiteRecord(id: UUID(), name: name, entryPath: entryPath,
                                    date: Date(), bookmark: bookmark)
            // Re-importing a site with the same name replaces the old entry.
            if let existing = history.first(where: { $0.name == name }) {
                delete(existing)
            }
            history.insert(record, at: 0)
            trimHistory()
            saveHistory()
            // The scope started in importFolder stays active for the preview.
            site = ImportedSite(rootURL: rootURL, entryURL: entryURL, name: name)
            return
        }

        // Sandbox-copy path: ZIP imports and the bookmark fallback. If
        // persistence fails the preview still works from the source.
        let fm = FileManager.default
        let record = SiteRecord(id: UUID(), name: name, entryPath: entryPath,
                                date: Date(), bookmark: nil)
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
            trimHistory()
            saveHistory()

            site = ImportedSite(rootURL: persistentRoot,
                                entryURL: persistentRoot.appendingPathComponent(record.entryPath),
                                name: name)
        } catch {
            // Preview from the source directory without persistence.
            site = ImportedSite(rootURL: rootURL, entryURL: entryURL, name: name)
        }
    }

    /// Drops the oldest records beyond `historyLimit`, files included.
    private func trimHistory() {
        while history.count > historyLimit {
            let removed = history.removeLast()
            try? FileManager.default.removeItem(
                at: storeDirectory.appendingPathComponent(removed.id.uuidString))
        }
    }

    private func loadHistory() -> [SiteRecord] {
        guard let data = try? Data(contentsOf: manifestURL),
              let records = try? JSONDecoder().decode([SiteRecord].self, from: data) else {
            return []
        }
        // Drop records whose files are gone. Bookmarked records are fully
        // checked when opened; here we only verify the bookmark resolves.
        let fm = FileManager.default
        return records.filter { record in
            if let bookmark = record.bookmark {
                var isStale = false
                return (try? URL(resolvingBookmarkData: bookmark,
                                 bookmarkDataIsStale: &isStale)) != nil
            }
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

    /// Starts a security-scoped access claim on `url`, releasing any current
    /// one. Calls to begin/stop must stay balanced — leaking them exhausts
    /// the app's kernel resources.
    private func beginScope(_ url: URL) {
        stopScope()
        if url.startAccessingSecurityScopedResource() {
            activeScopeURL = url
        }
    }

    private func stopScope() {
        activeScopeURL?.stopAccessingSecurityScopedResource()
        activeScopeURL = nil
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
