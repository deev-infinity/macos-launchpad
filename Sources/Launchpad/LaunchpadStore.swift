import AppKit
import Combine
import SwiftUI

enum DropIntent: Equatable {
    case none
    case reorder(page: Int, index: Int)
    case createFolder(targetAppPath: String)
    case addToFolder(folderId: UUID)
}

enum DragOrigin {
    case grid(page: Int, index: Int)
    case folder(folderId: UUID, index: Int)
}

struct DragSession {
    var origin: DragOrigin
    var entry: LaunchpadEntry
    var startLocation: CGPoint
    var currentLocation: CGPoint
    var dropIntent: DropIntent = .none
    var hasExtractedFromFolder: Bool = false
}

@MainActor
final class LaunchpadStore: ObservableObject {
    @Published var pages: [[LaunchpadEntry]] = [[]]
    @Published var currentPage: Int = 0
    @Published var searchQuery: String = ""
    @Published var openFolderId: UUID? = nil
    @Published var isEditingFolderName: Bool = false
    @Published var isRefreshing: Bool = false
    @Published var dragSession: DragSession? = nil
    @Published var pagingDragOffset: CGFloat = 0

    // Geometry frames in "LaunchpadRoot" coordinate space
    var gridCellFrames: [String: CGRect] = [:]
    var folderCellFrames: [String: CGRect] = [:]
    var folderPanelFrame: CGRect = .zero
    var rootBounds: CGRect = .zero

    private var edgeHoverTimer: Timer?
    private var pendingEdgeDirection: Int = 0
    private var extractedFolderFallback: FolderItem?
    var onRequestHide: (() -> Void)?
    var onRequestRefocusSearch: (() -> Void)?

    init() {
        refresh(isInitial: true)
    }

    var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var allApps: [AppItem] {
        var result: [AppItem] = []
        for page in pages {
            for entry in page {
                switch entry {
                case .app(let app):
                    result.append(app)
                case .folder(let folder):
                    result.append(contentsOf: folder.apps)
                }
            }
        }
        return result
    }

    var filteredApps: [AppItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return allApps
            .filter { $0.matches(query: q) }
            .sorted { a, b in
                let ra = a.matchRank(query: q)
                let rb = b.matchRank(query: q)
                if ra != rb { return ra < rb }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    var isFolderOverlayVisuallyHidden: Bool {
        dragSession?.hasExtractedFromFolder == true
    }

    var openFolder: FolderItem? {
        guard let id = openFolderId else { return nil }
        for page in pages {
            for entry in page {
                if case .folder(let folder) = entry, folder.id == id {
                    return folder
                }
            }
        }
        if isFolderOverlayVisuallyHidden {
            return extractedFolderFallback
        }
        return nil
    }

    // MARK: - Refresh / Scan

    func refresh(isInitial: Bool = false) {
        if isRefreshing { return }
        isRefreshing = true

        if !isInitial {
            AppIconCache.shared.invalidateAll()
        }

        Task.detached(priority: .userInitiated) {
            let scanned = AppScanner.scanAllApplications()
            let persisted = AppScanner.loadLayout()
            let reconciled = AppScanner.reconcile(scannedApps: scanned, persisted: persisted)

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.pages = reconciled
                if self.currentPage >= self.pages.count {
                    self.currentPage = max(0, self.pages.count - 1)
                }
                if self.openFolderId != nil, self.openFolder == nil {
                    self.openFolderId = nil
                }
                AppScanner.saveLayout(pages: self.pages)
                AppIconCache.shared.prewarm(paths: scanned.map(\.bundlePath))
                self.isRefreshing = false
            }
        }
    }

    // MARK: - Navigation & Lifecycle

    func resetTransientStateForOpen() {
        searchQuery = ""
        openFolderId = nil
        isEditingFolderName = false
        dragSession = nil
        pagingDragOffset = 0
        cancelEdgeHover()
        if currentPage >= pages.count {
            currentPage = max(0, pages.count - 1)
        }
    }

    func goToPage(_ page: Int, animated: Bool = true) {
        let clamped = max(0, min(page, pages.count - 1))
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                currentPage = clamped
                pagingDragOffset = 0
            }
        } else {
            currentPage = clamped
            pagingDragOffset = 0
        }
        onRequestRefocusSearch?()
    }

    func nextPage() {
        if currentPage < pages.count - 1 {
            goToPage(currentPage + 1)
        }
    }

    func previousPage() {
        if currentPage > 0 {
            goToPage(currentPage - 1)
        }
    }

    func handleEscape() {
        if isEditingFolderName {
            isEditingFolderName = false
            return
        }
        if openFolderId != nil {
            closeFolder()
            return
        }
        onRequestHide?()
    }

    func handleBackgroundClick() {
        if isEditingFolderName {
            isEditingFolderName = false
            return
        }
        if openFolderId != nil {
            closeFolder()
            return
        }
        onRequestHide?()
    }

    func openFolder(_ folder: FolderItem) {
        isEditingFolderName = false
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            openFolderId = folder.id
        }
    }

    func closeFolder() {
        isEditingFolderName = false
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            openFolderId = nil
        }
        onRequestRefocusSearch?()
    }

    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Новая папка" : trimmed
        for pIdx in pages.indices {
            for eIdx in pages[pIdx].indices {
                if case .folder(var folder) = pages[pIdx][eIdx], folder.id == id {
                    folder.name = finalName
                    pages[pIdx][eIdx] = .folder(folder)
                    AppScanner.saveLayout(pages: pages)
                    return
                }
            }
        }
    }

    // MARK: - App Launching

    func launch(_ app: AppItem) {
        let url = URL(fileURLWithPath: app.bundlePath)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true

        onRequestHide?()

        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                NSLog("Launchpad: Failed to open \(app.bundlePath): \(error.localizedDescription)")
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    func launchFirstSearchResult() {
        guard isSearching, let first = filteredApps.first else { return }
        launch(first)
    }

    // MARK: - Drag and Drop

    func startGridDrag(entry: LaunchpadEntry, page: Int, index: Int, location: CGPoint) {
        guard dragSession == nil else { return }
        dragSession = DragSession(
            origin: .grid(page: page, index: index),
            entry: entry,
            startLocation: location,
            currentLocation: location
        )
        updateDropIntent(at: location)
    }

    func startFolderDrag(app: AppItem, folderId: UUID, index: Int, location: CGPoint) {
        guard dragSession == nil else { return }
        dragSession = DragSession(
            origin: .folder(folderId: folderId, index: index),
            entry: .app(app),
            startLocation: location,
            currentLocation: location
        )
        updateDropIntent(at: location)
    }

    func updateDrag(location: CGPoint) {
        guard var session = dragSession else { return }
        session.currentLocation = location

        // If dragging inside an open folder, check if cursor left the folder panel
        if case .folder(let folderId, let index) = session.origin, openFolderId == folderId {
            let expandedBounds = folderPanelFrame.insetBy(dx: -24, dy: -24)
            if folderPanelFrame != .zero && !expandedBounds.contains(location) {
                // Extract app from folder onto current main grid page
                if case .app(let app) = session.entry {
                    extractAppFromFolder(app: app, folderId: folderId, originalIndex: index)
                    session.hasExtractedFromFolder = true
                    // Re-anchor origin to an appended virtual index on currentPage
                    let pageCount = pages[currentPage].count
                    session.origin = .grid(page: currentPage, index: pageCount)
                    dragSession = session
                    isEditingFolderName = false
                    updateDropIntent(at: location)
                    return
                }
            } else {
                dragSession = session
                updateFolderReorderPreview(location: location, folderId: folderId)
                return
            }
        }

        dragSession = session
        updateDropIntent(at: location)
        checkEdgeHover(location: location)
    }

    func endDrag() {
        cancelEdgeHover()
        guard let session = dragSession else { return }
        let extracted = session.hasExtractedFromFolder
        dragSession = nil

        // If still inside an open folder (not extracted), keep folder open and save order
        if case .folder = session.origin, openFolderId != nil, !extracted {
            AppScanner.saveLayout(pages: pages)
            return
        }

        if extracted {
            extractedFolderFallback = nil
            closeFolder()
        }

        performGridDrop(session: session)
    }

    private func updateFolderReorderPreview(location: CGPoint, folderId: UUID) {
        guard let folderLoc = locateFolder(id: folderId) else { return }
        guard case .folder(var folder) = pages[folderLoc.page][folderLoc.index] else { return }
        guard let session = dragSession, case .app(let draggedApp) = session.entry else { return }

        guard let currentIdx = folder.apps.firstIndex(where: { $0.bundlePath == draggedApp.bundlePath }) else {
            return
        }

        for (idx, app) in folder.apps.enumerated() {
            guard idx != currentIdx, let frame = folderCellFrames[app.bundlePath] else { continue }
            if frame.contains(location) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    let moved = folder.apps.remove(at: currentIdx)
                    folder.apps.insert(moved, at: idx)
                    pages[folderLoc.page][folderLoc.index] = .folder(folder)
                }
                break
            }
        }
    }

    private func extractAppFromFolder(app: AppItem, folderId: UUID, originalIndex: Int) {
        guard let folderLoc = locateFolder(id: folderId) else { return }
        guard case .folder(var folder) = pages[folderLoc.page][folderLoc.index] else { return }

        extractedFolderFallback = folder
        folder.apps.removeAll { $0.bundlePath == app.bundlePath }

        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            if folder.apps.count == 1, let lastApp = folder.apps.first {
                // Classic Launchpad dissolves folder when 1 app remains
                pages[folderLoc.page][folderLoc.index] = .app(lastApp)
            } else if folder.apps.isEmpty {
                pages[folderLoc.page].remove(at: folderLoc.index)
            } else {
                pages[folderLoc.page][folderLoc.index] = .folder(folder)
            }
            // Place extracted app temporarily at end of currentPage (or replace on drop)
            pages[currentPage].append(.app(app))
        }
        AppScanner.saveLayout(pages: pages)
    }

    private func updateDropIntent(at location: CGPoint) {
        guard var session = dragSession else { return }
        guard pages.indices.contains(currentPage) else { return }

        let currentEntries = pages[currentPage]
        var newIntent: DropIntent = .none

        for (idx, entry) in currentEntries.enumerated() {
            if entry.id == session.entry.id { continue }
            guard let frame = gridCellFrames[entry.id] else { continue }

            if frame.contains(location) {
                // Inner icon zone for folder creation / add to folder
                let iconZone = CGRect(
                    x: frame.minX + frame.width * 0.24,
                    y: frame.minY + frame.height * 0.10,
                    width: frame.width * 0.52,
                    height: frame.height * 0.56
                )

                if iconZone.contains(location) {
                    switch (session.entry, entry) {
                    case (.app, .app(let targetApp)):
                        newIntent = .createFolder(targetAppPath: targetApp.bundlePath)
                    case (.app, .folder(let targetFolder)):
                        newIntent = .addToFolder(folderId: targetFolder.id)
                    default:
                        newIntent = .reorder(page: currentPage, index: idx)
                    }
                } else {
                    let insertIdx = location.x < frame.midX ? idx : idx + 1
                    newIntent = .reorder(page: currentPage, index: insertIdx)
                }
                break
            }
        }

        if newIntent == .none {
            // Find closest slot on current page for reorder
            var bestIdx = currentEntries.count
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, entry) in currentEntries.enumerated() {
                guard let frame = gridCellFrames[entry.id] else { continue }
                let rowBand = abs(location.y - frame.midY)
                let colDist = abs(location.x - frame.midX)
                let dist = rowBand * 2.0 + colDist
                if dist < bestDist {
                    bestDist = dist
                    bestIdx = location.x < frame.midX ? idx : idx + 1
                }
            }
            if bestDist < 220 {
                newIntent = .reorder(page: currentPage, index: bestIdx)
            } else {
                newIntent = .reorder(page: currentPage, index: currentEntries.count)
            }
        }

        session.dropIntent = newIntent
        dragSession = session
    }

    private func performGridDrop(session: DragSession) {
        // Locate dragged entry in pages (it may still be on original page or extracted to currentPage)
        guard let sourceLoc = locateEntry(id: session.entry.id) else {
            AppScanner.saveLayout(pages: pages)
            return
        }

        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            switch session.dropIntent {
            case .createFolder(let targetAppPath):
                guard case .app(let draggedApp) = session.entry else { break }
                guard let targetLoc = locateEntry(id: "app:\(targetAppPath)"),
                      case .app(let targetApp) = pages[targetLoc.page][targetLoc.index],
                      targetApp.bundlePath != draggedApp.bundlePath else { break }

                let newFolder = FolderItem(name: "Новая папка", apps: [targetApp, draggedApp])
                pages[targetLoc.page][targetLoc.index] = .folder(newFolder)
                // Remove dragged item from its source location (re-locating after replacement if needed)
                if sourceLoc.page == targetLoc.page && sourceLoc.index == targetLoc.index {
                    break
                }
                pages[sourceLoc.page].remove(at: sourceLoc.index)

            case .addToFolder(let folderId):
                guard case .app(let draggedApp) = session.entry else { break }
                guard let folderLoc = locateFolder(id: folderId),
                      case .folder(var folder) = pages[folderLoc.page][folderLoc.index] else { break }

                if !folder.apps.contains(where: { $0.bundlePath == draggedApp.bundlePath }) {
                    folder.apps.append(draggedApp)
                    pages[folderLoc.page][folderLoc.index] = .folder(folder)
                }
                pages[sourceLoc.page].remove(at: sourceLoc.index)

            case .reorder(let targetPage, let rawTargetIndex):
                guard pages.indices.contains(targetPage) else { break }
                let moved = pages[sourceLoc.page].remove(at: sourceLoc.index)
                var adjustedIndex = rawTargetIndex
                if sourceLoc.page == targetPage && sourceLoc.index < rawTargetIndex {
                    adjustedIndex -= 1
                }
                let clamped = max(0, min(adjustedIndex, pages[targetPage].count))
                pages[targetPage].insert(moved, at: clamped)

            case .none:
                break
            }

            pages = AppScanner.normalizeOverflow(pages: pages)
            if currentPage >= pages.count {
                currentPage = max(0, pages.count - 1)
            }
        }

        AppScanner.saveLayout(pages: pages)
    }

    // MARK: - Edge-hover paging during drag

    private func checkEdgeHover(location: CGPoint) {
        let width = rootBounds.width
        guard width > 0 else { return }

        let edgeMargin: CGFloat = 56
        var dir = 0
        if location.x < edgeMargin && currentPage > 0 {
            dir = -1
        } else if location.x > width - edgeMargin {
            if currentPage < pages.count - 1 || pages[currentPage].count > 1 {
                dir = 1
            }
        }

        if dir == 0 {
            cancelEdgeHover()
            return
        }

        if dir != pendingEdgeDirection {
            cancelEdgeHover()
            pendingEdgeDirection = dir
            edgeHoverTimer = Timer.scheduledTimer(withTimeInterval: 0.48, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.triggerEdgePageFlip(direction: dir)
                }
            }
        }
    }

    private func triggerEdgePageFlip(direction: Int) {
        pendingEdgeDirection = 0
        guard dragSession != nil else { return }
        if direction < 0 && currentPage > 0 {
            goToPage(currentPage - 1)
        } else if direction > 0 {
            if currentPage == pages.count - 1 {
                pages.append([])
            }
            goToPage(currentPage + 1)
        }
        if let loc = dragSession?.currentLocation {
            updateDropIntent(at: loc)
        }
    }

    private func cancelEdgeHover() {
        edgeHoverTimer?.invalidate()
        edgeHoverTimer = nil
        pendingEdgeDirection = 0
    }

    private func locateEntry(id: String) -> (page: Int, index: Int)? {
        for pIdx in pages.indices {
            for eIdx in pages[pIdx].indices {
                if pages[pIdx][eIdx].id == id {
                    return (pIdx, eIdx)
                }
            }
        }
        return nil
    }

    private func locateFolder(id: UUID) -> (page: Int, index: Int)? {
        for pIdx in pages.indices {
            for eIdx in pages[pIdx].indices {
                if case .folder(let folder) = pages[pIdx][eIdx], folder.id == id {
                    return (pIdx, eIdx)
                }
            }
        }
        return nil
    }
}
