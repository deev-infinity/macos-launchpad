import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: LaunchpadStore!
    private var window: LaunchpadWindow!
    private var hotKeyManager: HotKeyManager!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMainMenu()

        store = LaunchpadStore()
        window = LaunchpadWindow(store: store)

        store.onRequestHide = { [weak self] in
            self?.window.hideAnimated()
        }

        hotKeyManager = HotKeyManager { [weak self] in
            self?.toggleLaunchpad()
        }

        // Open overlay right on initial launch
        window.showAnimated()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window.isVisible {
            window.hideAnimated()
        } else {
            window.showAnimated()
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationWillResignActive(_ notification: Notification) {
        if window.isVisible {
            window.hideAnimated()
        }
    }

    private func toggleLaunchpad() {
        if window.isVisible {
            window.hideAnimated()
        } else {
            window.showAnimated()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Открыть Launchpad",
            action: #selector(menuShowLaunchpad),
            keyEquivalent: ""
        )
        appMenu.addItem(
            withTitle: "Обновить приложения",
            action: #selector(menuRefreshApps),
            keyEquivalent: "r"
        )
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(
            withTitle: "Завершить Launchpad",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu

        // Edit menu so Cmd+C / Cmd+V / Cmd+A work in search & folder rename fields
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Копировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Выбрать всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuShowLaunchpad() {
        window.showAnimated()
    }

    @objc private func menuRefreshApps() {
        store.refresh()
    }
}
