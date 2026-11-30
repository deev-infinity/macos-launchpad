import AppKit
import SwiftUI

// MARK: - Preference Keys for Hit-Testing

struct GridCellFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct FolderCellFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct FolderPanelFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

// MARK: - Main Launchpad View

struct LaunchpadView: View {
    @ObservedObject var store: LaunchpadStore
    @ObservedObject private var iconCache = AppIconCache.shared
    @State private var focusToken: Int = 0
    @State private var editingTitleDraft: String = ""

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Dark Monterey wallpaper tint over NSVisualEffectView
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.24),
                        Color.black.opacity(0.34),
                        Color.black.opacity(0.42)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    store.handleBackgroundClick()
                }

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, max(24, geo.size.height * 0.032))
                        .padding(.bottom, max(12, geo.size.height * 0.018))

                    if store.isSearching {
                        searchResultsView(size: geo.size)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        pagedGridView(size: geo.size)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        pageIndicatorDots
                            .padding(.top, 8)
                            .padding(.bottom, max(20, geo.size.height * 0.028))
                    }
                }
                .blur(radius: (store.openFolderId != nil && !store.isFolderOverlayVisuallyHidden) ? 12 : 0)
                .scaleEffect((store.openFolderId != nil && !store.isFolderOverlayVisuallyHidden) ? 0.96 : 1.0)
                .animation(.easeOut(duration: 0.2), value: store.openFolderId != nil && !store.isFolderOverlayVisuallyHidden)

                if let folder = store.openFolder {
                    folderOverlayView(folder: folder, size: geo.size)
                        .opacity(store.isFolderOverlayVisuallyHidden ? 0 : 1)
                        .allowsHitTesting(!store.isFolderOverlayVisuallyHidden)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        .zIndex(50)
                }

                if let drag = store.dragSession {
                    floatingDragOverlay(drag: drag, size: geo.size)
                        .zIndex(100)
                }
            }
            .coordinateSpace(name: "LaunchpadRoot")
            .onAppear {
                store.rootBounds = CGRect(origin: .zero, size: geo.size)
                store.onRequestRefocusSearch = {
                    focusToken += 1
                }
                focusToken += 1
            }
            .onChange(of: geo.size) { newSize in
                store.rootBounds = CGRect(origin: .zero, size: newSize)
            }
            .onPreferenceChange(GridCellFramesKey.self) { frames in
                store.gridCellFrames = frames
            }
            .onPreferenceChange(FolderCellFramesKey.self) { frames in
                store.folderCellFrames = frames
            }
            .onPreferenceChange(FolderPanelFrameKey.self) { frame in
                store.folderPanelFrame = frame
            }
            .onReceive(NotificationCenter.default.publisher(for: .launchpadDidShow)) { _ in
                focusToken += 1
            }
        }
    }

    // MARK: - Top Search & Refresh Bar

    private var topBar: some View {
        ZStack {
            // Centered Monterey Search Pill
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))

                SearchField(
                    text: $store.searchQuery,
                    placeholder: "Поиск",
                    shouldFocus: !store.isEditingFolderName && store.openFolderId == nil,
                    focusToken: focusToken,
                    onSubmit: {
                        store.launchFirstSearchResult()
                    },
                    onEscape: {
                        store.handleEscape()
                    },
                    onArrowLeft: {
                        if store.openFolderId == nil && !store.isSearching {
                            store.previousPage()
                        }
                    },
                    onArrowRight: {
                        if store.openFolderId == nil && !store.isSearching {
                            store.nextPage()
                        }
                    }
                )
                .frame(height: 22)

                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                        focusToken += 1
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(width: 268, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
            )

            // Subtle Top-Right Refresh Button (Cmd + R)
            HStack {
                Spacer()
                Button {
                    store.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.8))
                        .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                        .animation(
                            store.isRefreshing
                                ? .linear(duration: 0.75).repeatForever(autoreverses: false)
                                : .default,
                            value: store.isRefreshing
                        )
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Обновить список приложений (⌘R)")
                .padding(.trailing, 32)
            }
        }
    }

    // MARK: - 7x5 Paged Grid

    private func pagedGridView(size: CGSize) -> some View {
        let metrics = GridMetrics(screenSize: size)

        return GeometryReader { pagerGeo in
            let pageWidth = pagerGeo.size.width

            HStack(spacing: 0) {
                ForEach(Array(store.pages.enumerated()), id: \.offset) { pageIdx, entries in
                    pageGrid(
                        pageIndex: pageIdx,
                        entries: entries,
                        metrics: metrics,
                        isCurrentPage: pageIdx == store.currentPage
                    )
                    .frame(width: pageWidth, height: pagerGeo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.handleBackgroundClick()
                    }
                }
            }
            .offset(x: -CGFloat(store.currentPage) * pageWidth + store.pagingDragOffset)
        }
        .clipped()
    }

    private func pageGrid(
        pageIndex: Int,
        entries: [LaunchpadEntry],
        metrics: GridMetrics,
        isCurrentPage: Bool
    ) -> some View {
        let columns = Array(
            repeating: GridItem(.fixed(metrics.cellWidth), spacing: metrics.colSpacing),
            count: LaunchpadConstants.columns
        )

        return VStack {
            Spacer(minLength: 0)
            LazyVGrid(columns: columns, spacing: metrics.rowSpacing) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                    gridCell(
                        entry: entry,
                        pageIndex: pageIndex,
                        index: idx,
                        metrics: metrics,
                        trackFrames: isCurrentPage
                    )
                }
            }
            .frame(width: metrics.totalGridWidth, alignment: .topLeading)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func gridCell(
        entry: LaunchpadEntry,
        pageIndex: Int,
        index: Int,
        metrics: GridMetrics,
        trackFrames: Bool
    ) -> some View {
        let isBeingDragged = store.dragSession?.entry.id == entry.id
        let isFolderCreateTarget: Bool = {
            if case .app(let app) = entry,
               case .createFolder(let targetPath) = store.dragSession?.dropIntent {
                return targetPath == app.bundlePath
            }
            return false
        }()
        let isAddToFolderTarget: Bool = {
            if case .folder(let folder) = entry,
               case .addToFolder(let fid) = store.dragSession?.dropIntent {
                return fid == folder.id
            }
            return false
        }()
        let showInsertBefore: Bool = {
            if isCurrentPage(pageIndex),
               case .reorder(let p, let insertIdx) = store.dragSession?.dropIntent {
                return p == pageIndex && insertIdx == index && !isBeingDragged
            }
            return false
        }()

        ZStack(alignment: .leading) {
            if showInsertBefore {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.75))
                    .frame(width: 3, height: metrics.iconSize * 0.85)
                    .offset(x: -metrics.colSpacing * 0.5 - 1.5, y: -14)
                    .shadow(color: .white.opacity(0.6), radius: 4)
            }

            VStack(spacing: 8) {
                ZStack {
                    if isFolderCreateTarget {
                        RoundedRectangle(cornerRadius: metrics.iconSize * 0.22, style: .continuous)
                            .fill(Color.white.opacity(0.28))
                            .overlay(
                                RoundedRectangle(cornerRadius: metrics.iconSize * 0.22, style: .continuous)
                                    .stroke(Color.white.opacity(0.7), lineWidth: 1.5)
                            )
                            .frame(width: metrics.iconSize * 1.14, height: metrics.iconSize * 1.14)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }

                    entryIconView(entry: entry, iconSize: metrics.iconSize)
                        .scaleEffect(isAddToFolderTarget ? 1.12 : (isFolderCreateTarget ? 0.88 : 1.0))
                        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isFolderCreateTarget)
                        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isAddToFolderTarget)
                }
                .frame(width: metrics.iconSize, height: metrics.iconSize)

                Text(entry.displayTitle)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(width: metrics.cellWidth - 6, height: 34, alignment: .top)
                    .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1.5)
            }
            .frame(width: metrics.cellWidth, height: metrics.cellHeight)
        }
        .opacity(isBeingDragged ? 0.0 : 1.0)
        .contentShape(Rectangle())
        .background(
            GeometryReader { cellGeo in
                Color.clear.preference(
                    key: GridCellFramesKey.self,
                    value: trackFrames ? [entry.id: cellGeo.frame(in: .named("LaunchpadRoot"))] : [:]
                )
            }
        )
        .onTapGesture {
            guard store.dragSession == nil else { return }
            switch entry {
            case .app(let app):
                store.launch(app)
            case .folder(let folder):
                store.openFolder(folder)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("LaunchpadRoot"))
                .onChanged { value in
                    if store.dragSession == nil {
                        store.startGridDrag(
                            entry: entry,
                            page: pageIndex,
                            index: index,
                            location: value.location
                        )
                    } else {
                        store.updateDrag(location: value.location)
                    }
                }
                .onEnded { _ in
                    store.endDrag()
                }
        )
    }

    private func isCurrentPage(_ pageIndex: Int) -> Bool {
        pageIndex == store.currentPage
    }

    // MARK: - Icon Rendering

    @ViewBuilder
    private func entryIconView(entry: LaunchpadEntry, iconSize: CGFloat) -> some View {
        switch entry {
        case .app(let app):
            Image(nsImage: iconCache.icon(for: app.bundlePath))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .shadow(color: .black.opacity(0.38), radius: 8, x: 0, y: 4)

        case .folder(let folder):
            folderIconPreview(folder: folder, iconSize: iconSize)
        }
    }

    private func folderIconPreview(folder: FolderItem, iconSize: CGFloat) -> some View {
        let corner = iconSize * 0.22
        let pad = iconSize * 0.12
        let miniSpacing = iconSize * 0.045
        let miniSize = (iconSize - pad * 2 - miniSpacing * 2) / 3.0
        let miniApps = Array(folder.apps.prefix(9))

        return ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(.ultraThinMaterial)
                .background(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Color.white.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .stroke(Color.white.opacity(0.32), lineWidth: 1.0)
                )

            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(miniSize), spacing: miniSpacing), count: 3),
                spacing: miniSpacing
            ) {
                ForEach(miniApps) { app in
                    Image(nsImage: iconCache.icon(for: app.bundlePath))
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: miniSize, height: miniSize)
                }
            }
            .padding(pad)
            .frame(width: iconSize, height: iconSize, alignment: .topLeading)
        }
        .frame(width: iconSize, height: iconSize)
        .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
    }

    // MARK: - Open Folder Overlay

    private func folderOverlayView(folder: FolderItem, size: CGSize) -> some View {
        let panelWidth = min(max(520, size.width * 0.62), 780)
        let panelHeight = min(max(360, size.height * 0.56), 540)
        let iconSize: CGFloat = min(84, panelWidth / 7.4)
        let cols = folder.apps.count <= 9 ? 4 : 5
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: 18), count: cols)

        return ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if store.isEditingFolderName {
                        store.renameFolder(id: folder.id, newName: editingTitleDraft)
                        store.isEditingFolderName = false
                    } else {
                        store.closeFolder()
                    }
                }

            VStack(spacing: 22) {
                // Editable Folder Title
                Group {
                    if store.isEditingFolderName {
                        FolderTitleField(
                            text: $editingTitleDraft,
                            onCommit: {
                                store.renameFolder(id: folder.id, newName: editingTitleDraft)
                                store.isEditingFolderName = false
                            },
                            onCancel: {
                                store.isEditingFolderName = false
                            }
                        )
                        .frame(width: 340, height: 34)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                                )
                        )
                    } else {
                        Text(folder.name)
                            .font(.system(size: 28, weight: .medium))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.6), radius: 4, x: 0, y: 2)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingTitleDraft = folder.name
                                store.isEditingFolderName = true
                            }
                    }
                }

                // Folder Panel
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: gridCols, spacing: 22) {
                        ForEach(Array(folder.apps.enumerated()), id: \.element.id) { idx, app in
                            let isDragged = store.dragSession?.entry.id == "app:\(app.bundlePath)"
                            VStack(spacing: 8) {
                                Image(nsImage: iconCache.icon(for: app.bundlePath))
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: iconSize, height: iconSize)
                                    .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)

                                Text(app.name)
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(height: 32, alignment: .top)
                                    .shadow(color: .black.opacity(0.8), radius: 3, x: 0, y: 1)
                            }
                            .padding(6)
                            .opacity(isDragged ? 0.0 : 1.0)
                            .contentShape(Rectangle())
                            .background(
                                GeometryReader { cellGeo in
                                    Color.clear.preference(
                                        key: FolderCellFramesKey.self,
                                        value: [app.bundlePath: cellGeo.frame(in: .named("LaunchpadRoot"))]
                                    )
                                }
                            )
                            .onTapGesture {
                                guard store.dragSession == nil else { return }
                                store.launch(app)
                            }
                            .gesture(
                                DragGesture(minimumDistance: 8, coordinateSpace: .named("LaunchpadRoot"))
                                    .onChanged { value in
                                        if store.dragSession == nil {
                                            store.startFolderDrag(
                                                app: app,
                                                folderId: folder.id,
                                                index: idx,
                                                location: value.location
                                            )
                                        } else {
                                            store.updateDrag(location: value.location)
                                        }
                                    }
                                    .onEnded { _ in
                                        store.endDrag()
                                    }
                            )
                        }
                    }
                    .padding(32)
                }
                .frame(width: panelWidth, height: panelHeight)
                .background(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .background(
                            RoundedRectangle(cornerRadius: 34, style: .continuous)
                                .fill(Color.white.opacity(0.10))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 30, x: 0, y: 12)
                .background(
                    GeometryReader { panelGeo in
                        Color.clear.preference(
                            key: FolderPanelFrameKey.self,
                            value: panelGeo.frame(in: .named("LaunchpadRoot"))
                        )
                    }
                )
            }
        }
    }

    // MARK: - Search Results View

    private func searchResultsView(size: CGSize) -> some View {
        let results = store.filteredApps
        let metrics = GridMetrics(screenSize: size)
        let columns = Array(
            repeating: GridItem(.fixed(metrics.cellWidth), spacing: metrics.colSpacing),
            count: LaunchpadConstants.columns
        )

        return Group {
            if results.isEmpty {
                VStack {
                    Spacer()
                    Text("Приложения не найдены")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(.white.opacity(0.65))
                        .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 1)
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.handleBackgroundClick()
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: metrics.rowSpacing) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { idx, app in
                            VStack(spacing: 8) {
                                ZStack {
                                    if idx == 0 {
                                        RoundedRectangle(cornerRadius: metrics.iconSize * 0.24, style: .continuous)
                                            .fill(Color.white.opacity(0.14))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: metrics.iconSize * 0.24, style: .continuous)
                                                    .stroke(Color.white.opacity(0.45), lineWidth: 1.2)
                                            )
                                            .frame(width: metrics.iconSize + 14, height: metrics.iconSize + 14)
                                    }

                                    Image(nsImage: iconCache.icon(for: app.bundlePath))
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: metrics.iconSize, height: metrics.iconSize)
                                        .shadow(color: .black.opacity(0.38), radius: 8, x: 0, y: 4)
                                }
                                .frame(width: metrics.iconSize, height: metrics.iconSize)

                                Text(app.name)
                                    .font(.system(size: 13, weight: idx == 0 ? .medium : .regular))
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(width: metrics.cellWidth - 6, height: 34, alignment: .top)
                                    .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1.5)
                            }
                            .frame(width: metrics.cellWidth, height: metrics.cellHeight)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.launch(app)
                            }
                        }
                    }
                    .frame(width: metrics.totalGridWidth)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.handleBackgroundClick()
                }
            }
        }
    }

    // MARK: - Page Indicator Dots

    private var pageIndicatorDots: some View {
        HStack(spacing: 11) {
            ForEach(0..<max(1, store.pages.count), id: \.self) { idx in
                Button {
                    store.goToPage(idx)
                } label: {
                    Circle()
                        .fill(Color.white.opacity(idx == store.currentPage ? 0.95 : 0.32))
                        .frame(width: 8, height: 8)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: - Floating Drag Icon

    private func floatingDragOverlay(drag: DragSession, size: CGSize) -> some View {
        let metrics = GridMetrics(screenSize: size)
        return VStack(spacing: 8) {
            entryIconView(entry: drag.entry, iconSize: metrics.iconSize)
            Text(drag.entry.displayTitle)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1.5)
        }
        .scaleEffect(1.14)
        .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 8)
        .position(drag.currentLocation)
        .allowsHitTesting(false)
    }
}

// MARK: - Responsive Grid Metrics

private struct GridMetrics {
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let colSpacing: CGFloat
    let rowSpacing: CGFloat
    let iconSize: CGFloat
    let totalGridWidth: CGFloat

    init(screenSize: CGSize) {
        let hMargin = max(64, screenSize.width * 0.085)
        let availableW = min(max(720, screenSize.width - hMargin * 2), 1320)
        let availableH = max(440, screenSize.height - 175)

        self.colSpacing = max(12, availableW * 0.018)
        self.rowSpacing = max(10, availableH * 0.025)

        let rawCellW = (availableW - colSpacing * CGFloat(LaunchpadConstants.columns - 1)) / CGFloat(LaunchpadConstants.columns)
        let rawCellH = (availableH - rowSpacing * CGFloat(LaunchpadConstants.rows - 1)) / CGFloat(LaunchpadConstants.rows)

        self.cellWidth = rawCellW
        self.cellHeight = rawCellH
        self.iconSize = min(max(60, min(rawCellW * 0.64, rawCellH * 0.60)), 104)
        self.totalGridWidth = rawCellW * CGFloat(LaunchpadConstants.columns) + colSpacing * CGFloat(LaunchpadConstants.columns - 1)
    }
}
