import Foundation

enum LaunchpadConstants {
    static let columns = 7
    static let rows = 5
    static let itemsPerPage = columns * rows // 35
}

struct AppScanner {
    static let scanRoots: [String] = [
        "/Applications",
        "/System/Applications",
        "/System/Applications/Utilities",
        NSString(string: "~/Applications").expandingTildeInPath,
        "/System/Cryptexes/App/System/Applications",
        NSString(string: "~/Desktop").expandingTildeInPath
    ]

    static var layoutFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSString(string: "~/Library/Application Support").expandingTildeInPath)
        return appSupport
            .appendingPathComponent("CustomLaunchpad", isDirectory: true)
            .appendingPathComponent("layout.json")
    }

    static func scanAllApplications() -> [AppItem] {
        let fm = FileManager.default
        let selfBundlePath = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let selfBundleId = Bundle.main.bundleIdentifier

        var seenCanonicalPaths = Set<String>()
        var seenBundleIDs = Set<String>()
        var collected: [AppItem] = []

        for rootPath in scanRoots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rootPath, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
            scanDirectory(
                rootURL,
                depth: 1,
                maxDepth: 2,
                fm: fm,
                selfBundlePath: selfBundlePath,
                selfBundleId: selfBundleId,
                seenPaths: &seenCanonicalPaths,
                seenBundleIDs: &seenBundleIDs,
                results: &collected
            )
        }

        collected.sort {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return collected
    }

    private static func scanDirectory(
        _ directory: URL,
        depth: Int,
        maxDepth: Int,
        fm: FileManager,
        selfBundlePath: String,
        selfBundleId: String?,
        seenPaths: inout Set<String>,
        seenBundleIDs: inout Set<String>,
        results: inout [AppItem]
    ) {
        guard depth <= maxDepth else { return }

        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children {
            let resolvedURL = child.resolvingSymlinksInPath().standardizedFileURL
            let ext = resolvedURL.pathExtension.lowercased()

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolvedURL.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            if ext == "app" {
                let canonicalPath = resolvedURL.path
                if canonicalPath == selfBundlePath { continue }
                if seenPaths.contains(canonicalPath) { continue }

                guard let item = makeAppItem(from: resolvedURL, originalURL: child, fm: fm) else {
                    continue
                }

                if let bid = item.bundleIdentifier {
                    if bid == selfBundleId { continue }
                    // Avoid duplicate entries when an app appears both directly and via .localized/alias
                    if seenBundleIDs.contains(bid) && child.deletingLastPathComponent().pathExtension.lowercased() == "localized" {
                        continue
                    }
                    seenBundleIDs.insert(bid)
                }

                seenPaths.insert(canonicalPath)
                results.append(item)
            } else if depth < maxDepth {
                // Skip package-like bundles (e.g. .prefPane, .framework, .pkg)
                let dirExt = child.pathExtension.lowercased()
                if dirExt == "framework" || dirExt == "bundle" || dirExt == "plugin" || dirExt == "xpc" {
                    continue
                }
                scanDirectory(
                    resolvedURL,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    fm: fm,
                    selfBundlePath: selfBundlePath,
                    selfBundleId: selfBundleId,
                    seenPaths: &seenPaths,
                    seenBundleIDs: &seenBundleIDs,
                    results: &results
                )
            }
        }
    }

    private static func makeAppItem(from resolvedURL: URL, originalURL: URL, fm: FileManager) -> AppItem? {
        let infoPlistURL = resolvedURL.appendingPathComponent("Contents/Info.plist")
        let rootInfoPlistURL = resolvedURL.appendingPathComponent("Info.plist")
        guard fm.fileExists(atPath: infoPlistURL.path) || fm.fileExists(atPath: rootInfoPlistURL.path) else {
            return nil
        }

        let bundle = Bundle(url: resolvedURL)
        let info = bundle?.infoDictionary
        let locInfo = bundle?.localizedInfoDictionary

        if let isBackgroundOnly = info?["LSBackgroundOnly"] as? Bool, isBackgroundOnly {
            return nil
        }
        if let isBackgroundOnlyStr = info?["LSBackgroundOnly"] as? String,
           isBackgroundOnlyStr == "1" || isBackgroundOnlyStr.lowercased() == "true" {
            return nil
        }

        let rawFileName = resolvedURL.deletingPathExtension().lastPathComponent

        var fmDisplayName = fm.displayName(atPath: originalURL.path)
        if fmDisplayName.lowercased().hasSuffix(".app") {
            fmDisplayName = String(fmDisplayName.dropLast(4))
        }

        let candidates: [String?] = [
            locInfo?["CFBundleDisplayName"] as? String,
            locInfo?["CFBundleName"] as? String,
            fmDisplayName != rawFileName ? fmDisplayName : nil,
            info?["CFBundleDisplayName"] as? String,
            info?["CFBundleName"] as? String,
            fmDisplayName,
            rawFileName
        ]

        var chosenName = rawFileName
        for candidate in candidates {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                chosenName = value.lowercased().hasSuffix(".app") ? String(value.dropLast(4)) : value
                break
            }
        }

        let bundleId = bundle?.bundleIdentifier

        return AppItem(
            bundlePath: resolvedURL.path,
            bundleIdentifier: bundleId,
            name: chosenName,
            fileName: rawFileName
        )
    }

    // MARK: - Persistence & Reconciliation

    static func loadLayout() -> PersistedLayout? {
        let url = layoutFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(PersistedLayout.self, from: data)
        } catch {
            return nil
        }
    }

    static func saveLayout(pages: [[LaunchpadEntry]]) {
        let url = layoutFileURL
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dto = PersistedLayout(
                version: 1,
                pages: pages.map { page in
                    page.map { entry in
                        switch entry {
                        case .app(let app):
                            return .app(app)
                        case .folder(let folder):
                            return .folder(folder)
                        }
                    }
                }
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(dto)
            try data.write(to: url, options: [.atomic])
        } catch {
            NSLog("Launchpad: Failed to save layout: \(error)")
        }
    }

    static func reconcile(scannedApps: [AppItem], persisted: PersistedLayout?) -> [[LaunchpadEntry]] {
        guard let persisted, !persisted.pages.isEmpty else {
            return paginate(apps: scannedApps)
        }

        var byPath: [String: AppItem] = [:]
        var byBundleID: [String: [AppItem]] = [:]
        for app in scannedApps {
            byPath[app.bundlePath] = app
            if let bid = app.bundleIdentifier {
                byBundleID[bid, default: []].append(app)
            }
        }

        var usedPaths = Set<String>()

        func resolveApp(path: String?, bundleId: String?) -> AppItem? {
            if let path, let exact = byPath[path], !usedPaths.contains(exact.bundlePath) {
                usedPaths.insert(exact.bundlePath)
                return exact
            }
            if let bundleId, let candidates = byBundleID[bundleId] {
                if let unused = candidates.first(where: { !usedPaths.contains($0.bundlePath) }) {
                    usedPaths.insert(unused.bundlePath)
                    return unused
                }
            }
            return nil
        }

        var reconciledPages: [[LaunchpadEntry]] = []

        for page in persisted.pages {
            var newPage: [LaunchpadEntry] = []
            for entry in page {
                switch entry.kind {
                case .app:
                    if let resolved = resolveApp(path: entry.bundlePath, bundleId: entry.bundleIdentifier) {
                        newPage.append(.app(resolved))
                    }
                case .folder:
                    let resolvedFolderApps = (entry.apps ?? []).compactMap {
                        resolveApp(path: $0.bundlePath, bundleId: $0.bundleIdentifier)
                    }
                    if resolvedFolderApps.count >= 2 {
                        let folder = FolderItem(
                            id: entry.folderId ?? UUID(),
                            name: entry.folderName ?? "Новая папка",
                            apps: resolvedFolderApps
                        )
                        newPage.append(.folder(folder))
                    } else if let single = resolvedFolderApps.first {
                        newPage.append(.app(single))
                    }
                }
            }
            if !newPage.isEmpty {
                reconciledPages.append(newPage)
            }
        }

        // Append newly discovered apps not yet placed
        let remainingApps = scannedApps.filter { !usedPaths.contains($0.bundlePath) }
        if !remainingApps.isEmpty {
            if reconciledPages.isEmpty {
                reconciledPages = paginate(apps: remainingApps)
            } else {
                for app in remainingApps {
                    if let lastCount = reconciledPages.last?.count, lastCount < LaunchpadConstants.itemsPerPage {
                        reconciledPages[reconciledPages.count - 1].append(.app(app))
                    } else {
                        reconciledPages.append([.app(app)])
                    }
                }
            }
        }

        if reconciledPages.isEmpty {
            return [[]]
        }
        return normalizeOverflow(pages: reconciledPages)
    }

    static func paginate(apps: [AppItem]) -> [[LaunchpadEntry]] {
        guard !apps.isEmpty else { return [[]] }
        var pages: [[LaunchpadEntry]] = []
        var idx = 0
        while idx < apps.count {
            let end = min(idx + LaunchpadConstants.itemsPerPage, apps.count)
            let chunk = apps[idx..<end].map { LaunchpadEntry.app($0) }
            pages.append(chunk)
            idx = end
        }
        return pages
    }

    static func normalizeOverflow(pages: [[LaunchpadEntry]]) -> [[LaunchpadEntry]] {
        var result = pages.filter { !$0.isEmpty }
        var i = 0
        while i < result.count {
            if result[i].count > LaunchpadConstants.itemsPerPage {
                let overflow = Array(result[i].dropFirst(LaunchpadConstants.itemsPerPage))
                result[i] = Array(result[i].prefix(LaunchpadConstants.itemsPerPage))
                if i + 1 < result.count {
                    result[i + 1].insert(contentsOf: overflow, at: 0)
                } else {
                    result.append(overflow)
                }
            }
            i += 1
        }
        return result.isEmpty ? [[]] : result
    }
}
