import AppKit
import Foundation
import UniformTypeIdentifiers

struct AppItem: Identifiable, Hashable, Codable, Sendable {
    var id: String { bundlePath }
    let bundlePath: String
    let bundleIdentifier: String?
    let name: String
    let fileName: String

    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        if name.localizedCaseInsensitiveContains(q) { return true }
        if fileName.localizedCaseInsensitiveContains(q) { return true }
        if let bid = bundleIdentifier, bid.localizedCaseInsensitiveContains(q) { return true }
        return false
    }

    func matchRank(query: String) -> Int {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerName = name.lowercased()
        let lowerFile = fileName.lowercased()
        if lowerName.hasPrefix(q) || lowerFile.hasPrefix(q) { return 0 }
        if lowerName.contains(" " + q) || lowerFile.contains(" " + q) { return 1 }
        if lowerName.contains(q) || lowerFile.contains(q) { return 2 }
        return 3
    }
}

struct FolderItem: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var apps: [AppItem]

    init(id: UUID = UUID(), name: String = "Новая папка", apps: [AppItem]) {
        self.id = id
        self.name = name
        self.apps = apps
    }
}

enum LaunchpadEntry: Identifiable, Hashable, Sendable {
    case app(AppItem)
    case folder(FolderItem)

    var id: String {
        switch self {
        case .app(let app):
            return "app:\(app.bundlePath)"
        case .folder(let folder):
            return "folder:\(folder.id.uuidString)"
        }
    }

    var displayTitle: String {
        switch self {
        case .app(let app): return app.name
        case .folder(let folder): return folder.name
        }
    }
}

// MARK: - Persistence DTOs

struct PersistedLayout: Codable {
    var version: Int = 1
    var pages: [[PersistedEntry]]
}

struct PersistedApp: Codable {
    var bundlePath: String
    var bundleIdentifier: String?
}

struct PersistedEntry: Codable {
    enum Kind: String, Codable {
        case app
        case folder
    }

    var kind: Kind
    var bundlePath: String?
    var bundleIdentifier: String?
    var folderId: UUID?
    var folderName: String?
    var apps: [PersistedApp]?

    static func app(_ item: AppItem) -> PersistedEntry {
        PersistedEntry(
            kind: .app,
            bundlePath: item.bundlePath,
            bundleIdentifier: item.bundleIdentifier,
            folderId: nil,
            folderName: nil,
            apps: nil
        )
    }

    static func folder(_ folder: FolderItem) -> PersistedEntry {
        PersistedEntry(
            kind: .folder,
            bundlePath: nil,
            bundleIdentifier: nil,
            folderId: folder.id,
            folderName: folder.name,
            apps: folder.apps.map { PersistedApp(bundlePath: $0.bundlePath, bundleIdentifier: $0.bundleIdentifier) }
        )
    }
}

// MARK: - High-Resolution Icon Cache

@MainActor
final class AppIconCache: ObservableObject {
    static let shared = AppIconCache()

    private var cache: [String: NSImage] = [:]
    private lazy var fallbackIcon: NSImage = {
        let base = NSWorkspace.shared.icon(for: .applicationBundle)
        return Self.rasterize(image: base, size: 256) ?? base
    }()

    func icon(for path: String) -> NSImage {
        if let cached = cache[path] {
            return cached
        }
        let loaded = loadSafeHighResIcon(forFile: path)
        cache[path] = loaded
        return loaded
    }

    func prewarm(paths: [String]) {
        for path in paths where cache[path] == nil {
            cache[path] = loadSafeHighResIcon(forFile: path)
        }
    }

    func invalidateAll() {
        cache.removeAll()
    }

    private func loadSafeHighResIcon(forFile path: String) -> NSImage {
        guard FileManager.default.fileExists(atPath: path) else {
            return fallbackIcon
        }

        let rawIcon = NSWorkspace.shared.icon(forFile: path)
        if rawIcon.isValid, !rawIcon.representations.isEmpty, rawIcon.size.width > 0, rawIcon.size.height > 0 {
            if let highRes = Self.rasterize(image: rawIcon, size: 256) {
                return highRes
            }
            return rawIcon
        }

        if let bundle = Bundle(path: path),
           let iconFileName = (bundle.infoDictionary?["CFBundleIconFile"] as? String)
            ?? (bundle.infoDictionary?["CFBundleIconName"] as? String) {
            if let url = bundle.url(forResource: iconFileName, withExtension: nil)
                ?? bundle.url(forResource: iconFileName, withExtension: "icns"),
               let img = NSImage(contentsOf: url),
               let highRes = Self.rasterize(image: img, size: 256) {
                return highRes
            }
        }

        return fallbackIcon
    }

    private static func rasterize(image: NSImage, size: CGFloat) -> NSImage? {
        let targetSize = NSSize(width: size, height: size)
        let rect = NSRect(origin: .zero, size: targetSize)

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size),
            pixelsHigh: Int(size),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let bitmapRep = rep else { return nil }
        bitmapRep.size = targetSize

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        guard let ctx = NSGraphicsContext(bitmapImageRep: bitmapRep) else { return nil }
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        image.draw(
            in: rect,
            from: .zero,
            operation: .copy,
            fraction: 1.0,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.high]
        )

        let result = NSImage(size: targetSize)
        result.addRepresentation(bitmapRep)
        return result
    }
}
