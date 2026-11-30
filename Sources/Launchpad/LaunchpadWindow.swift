import AppKit
import SwiftUI

extension Notification.Name {
    static let launchpadDidShow = Notification.Name("LaunchpadDidShowNotification")
}

final class LaunchpadWindow: NSWindow {
    private let store: LaunchpadStore
    private var eventMonitor: Any?

    // Trackpad swipe state
    private var swipeAccumulatedX: CGFloat = 0
    private var isSwipingTrackpad: Bool = false
    private var lastWheelPageTurnTime: Date = .distantPast
    private var wantsVisible: Bool = false

    init(store: LaunchpadStore) {
        self.store = store

        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.level = .screenSaver
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovable = false
        self.isReleasedWhenClosed = false
        self.acceptsMouseMovedEvents = true
        self.appearance = NSAppearance(named: .darkAqua)

        let effectView = NSVisualEffectView(frame: NSRect(origin: .zero, size: screenFrame.size))
        effectView.autoresizingMask = [.width, .height]
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.appearance = NSAppearance(named: .darkAqua)

        let hostingView = NSHostingView(rootView: LaunchpadView(store: store))
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = effectView.bounds
        effectView.addSubview(hostingView)

        self.contentView = effectView
        installEventMonitor()
    }

    deinit {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func showAnimated() {
        wantsVisible = true
        let targetScreen = currentCursorScreen() ?? NSScreen.main
        if let screen = targetScreen {
            setFrame(screen.frame, display: true)
        }

        store.resetTransientStateForOpen()

        alphaValue = 0
        if let layer = contentView?.layer ?? {
            contentView?.wantsLayer = true
            return contentView?.layer
        }() {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: frame.width / 2, y: frame.height / 2)
            layer.setAffineTransform(CGAffineTransform(scaleX: 1.05, y: 1.05))
        }

        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().alphaValue = 1.0
            if let layer = self.contentView?.layer {
                layer.setAffineTransform(.identity)
            }
        }

        NotificationCenter.default.post(name: .launchpadDidShow, object: nil)
    }

    func hideAnimated() {
        guard isVisible else { return }
        wantsVisible = false

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.wantsVisible else { return }
                self.orderOut(nil)
                self.alphaValue = 1.0
            }
        })
    }

    private func currentCursorScreen() -> NSScreen? {
        let mouseLoc = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
    }

    private func installEventMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            guard let self, self.isVisible, self.isKeyWindow else { return event }
            if event.type == .keyDown {
                return self.handleKeyDown(event) ? nil : event
            } else if event.type == .scrollWheel {
                self.handleScrollWheel(event)
                return event
            }
            return event
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        // Cmd + R -> Refresh
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "r" {
            store.refresh()
            return true
        }

        // Esc
        if event.keyCode == 53 {
            if !store.isEditingFolderName {
                store.handleEscape()
                return true
            }
            return false
        }

        // Left / Right arrows when not searching and not editing folder
        if !store.isSearching && store.openFolderId == nil && !store.isEditingFolderName {
            if event.keyCode == 123 { // Left arrow
                store.previousPage()
                return true
            }
            if event.keyCode == 124 { // Right arrow
                store.nextPage()
                return true
            }
        }

        // If user types printable text anywhere while search isn't focused (and not editing folder), route to search
        if !store.isEditingFolderName && store.openFolderId == nil,
           !(firstResponder is NSTextView),
           !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control),
           !event.modifierFlags.contains(.option),
           let chars = event.characters, !chars.isEmpty,
           let scalar = chars.unicodeScalars.first,
           !CharacterSet.controlCharacters.contains(scalar) {
            store.searchQuery.append(chars)
            store.onRequestRefocusSearch?()
            return true
        }

        return false
    }

    private func handleScrollWheel(_ event: NSEvent) {
        guard store.openFolderId == nil, !store.isSearching, store.dragSession == nil else {
            return
        }

        if event.hasPreciseScrollingDeltas {
            // Trackpad two-finger swipe
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY

            switch event.phase {
            case .began, .mayBegin:
                swipeAccumulatedX = 0
                isSwipingTrackpad = abs(dx) >= abs(dy)
            case .changed:
                if !isSwipingTrackpad && abs(dx) > abs(dy) * 1.2 && abs(dx) > 2 {
                    isSwipingTrackpad = true
                }
                if isSwipingTrackpad {
                    swipeAccumulatedX += dx
                    // Rubber-band resistance at edges
                    var offset = swipeAccumulatedX
                    if (store.currentPage == 0 && offset > 0) ||
                        (store.currentPage == store.pages.count - 1 && offset < 0) {
                        offset *= 0.28
                    }
                    store.pagingDragOffset = offset
                }
            case .ended, .cancelled:
                if isSwipingTrackpad {
                    let threshold: CGFloat = 75
                    if swipeAccumulatedX < -threshold && store.currentPage < store.pages.count - 1 {
                        store.nextPage()
                    } else if swipeAccumulatedX > threshold && store.currentPage > 0 {
                        store.previousPage()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            store.pagingDragOffset = 0
                        }
                    }
                }
                swipeAccumulatedX = 0
                isSwipingTrackpad = false
            default:
                break
            }
        } else {
            // Discrete mouse wheel
            let now = Date()
            guard now.timeIntervalSince(lastWheelPageTurnTime) > 0.28 else { return }

            let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX
                : event.scrollingDeltaY

            if delta < -0.5 && store.currentPage < store.pages.count - 1 {
                lastWheelPageTurnTime = now
                store.nextPage()
            } else if delta > 0.5 && store.currentPage > 0 {
                lastWheelPageTurnTime = now
                store.previousPage()
            }
        }
    }
}
