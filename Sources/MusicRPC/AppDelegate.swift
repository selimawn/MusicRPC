import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = PresenceEngine()
    private var statusItem: NSStatusItem!
    private var settingsController: SettingsWindowController?
    private var lastStatus: PresenceEngine.Status?
    private var pendingStatus: PresenceEngine.Status?
    private var menuIsOpen = false
    private var lastAccessibilityHelp = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        engine.onStatus = { [weak self] status in
            guard let self else { return }
            self.lastStatus = status
            if self.menuIsOpen {
                self.pendingStatus = status
            } else {
                self.updateStatusItem(status)
            }
            self.settingsController?.update(status: status)
        }
        engine.start()

        if CommandLine.arguments.contains("--settings") {
            DispatchQueue.main.async { [weak self] in
                self?.openSettings()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(showAlreadyRunningAlert),
            name: AppNotification.secondInstance,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        Log.write("MusicRPC launched (bundle: \(Bundle.main.bundlePath))")
        Log.write(
            "i18n: preferred=\(Bundle.main.preferredLocalizations) " +
            "localizations=\(Bundle.main.localizations) settings=\(L("settings.window_title"))"
        )
        Log.write("Storefront: \(AppLocale.countryCode)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        engine.stop(clear: true)
        Log.write("MusicRPC terminated")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openSettings()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme?.lowercased() == "musicrpc" }) else { return }
        openSettings()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(
            title: L("menu.settings"),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: L("menu.quit"),
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L("menu.edit"))
        editMenu.addItem(withTitle: L("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("menu.select_all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("menu.window"))
        windowMenu.addItem(withTitle: L("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: L("menu.miniaturize"), action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "MusicRPC")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.toolTip = nil
            button.setAccessibilityTitle("MusicRPC")
            button.setAccessibilityLabel("MusicRPC")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusItem(_ status: PresenceEngine.Status) {
        let prefs = Preferences.shared
        guard let button = statusItem.button else { return }

        button.appearsDisabled = !status.enabled
        button.toolTip = nil

        if prefs.showTrackInMenuBar, let track = status.nowPlaying, track.hasTrack {
            if statusItem.length != NSStatusItem.variableLength {
                statusItem.length = NSStatusItem.variableLength
            }
            let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let short = title.count > 32 ? String(title.prefix(31)) + "…" : title
            let newTitle = short.isEmpty ? "" : " " + short
            if button.title != newTitle {
                button.title = newTitle
                button.imagePosition = .imageLeading
                button.font = .menuBarFont(ofSize: 12)
            }
        } else {
            if statusItem.length != NSStatusItem.squareLength {
                statusItem.length = NSStatusItem.squareLength
            }
            if button.title != "" {
                button.title = ""
                button.imagePosition = .imageOnly
            }
        }

        var help = "MusicRPC"
        if !status.enabled {
            help += " — " + L("tooltip.disabled")
        } else if let track = status.nowPlaying, track.hasTrack {
            help += " — \(track.title) — \(track.artist)"
        } else {
            help += " — " + L("tooltip.no_music")
        }
        if help != lastAccessibilityHelp {
            lastAccessibilityHelp = help
            button.setAccessibilityLabel(help)
            button.setAccessibilityHelp(help)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        statusItem.button?.toolTip = nil
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        if let pendingStatus {
            self.pendingStatus = nil
            updateStatusItem(pendingStatus)
        } else if let lastStatus {
            updateStatusItem(lastStatus)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = lastStatus

        let header = NSMenuItem(title: "MusicRPC", action: nil, keyEquivalent: "")
        header.attributedTitle = NSAttributedString(
            string: "MusicRPC",
            attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]
        )
        header.isEnabled = false
        menu.addItem(header)

        if let track = status?.nowPlaying, track.hasTrack {
            let titleItem = NSMenuItem(title: track.title, action: nil, keyEquivalent: "")
            titleItem.attributedTitle = NSAttributedString(
                string: "♪ \(track.title)",
                attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]
            )
            titleItem.isEnabled = false
            menu.addItem(titleItem)

            let subtitle = [track.artist, track.album]
                .filter { !$0.isEmpty }
                .joined(separator: " — ")
            if !subtitle.isEmpty {
                let subtitleItem = NSMenuItem(title: subtitle, action: nil, keyEquivalent: "")
                subtitleItem.attributedTitle = NSAttributedString(
                    string: subtitle,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11),
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ]
                )
                subtitleItem.isEnabled = false
                menu.addItem(subtitleItem)
            }
            if track.state == .paused {
                let paused = NSMenuItem(title: L("menu.paused"), action: nil, keyEquivalent: "")
                paused.isEnabled = false
                menu.addItem(paused)
            }

            let copy = NSMenuItem(
                title: L("menu.copy_track"),
                action: #selector(copyTrackInfo),
                keyEquivalent: ""
            )
            copy.target = self
            menu.addItem(copy)

            if status?.artwork?.trackURL != nil {
                let openTrack = NSMenuItem(
                    title: L("menu.open_track"),
                    action: #selector(openCurrentTrack),
                    keyEquivalent: ""
                )
                openTrack.target = self
                menu.addItem(openTrack)
            }
        } else {
            let idle = NSMenuItem(title: L("menu.no_music"), action: nil, keyEquivalent: "")
            idle.isEnabled = false
            menu.addItem(idle)
        }

        menu.addItem(.separator())

        let rpcText: String
        let rpcColor: NSColor
        if status?.enabled == false {
            rpcText = L("menu.rpc.disabled")
            rpcColor = .secondaryLabelColor
        } else {
            switch status?.rpcState ?? .disconnected {
            case .ready:
                rpcText = L("menu.rpc.ready")
                rpcColor = .systemGreen
            case .connecting:
                rpcText = L("menu.rpc.connecting")
                rpcColor = .systemOrange
            case .disconnected:
                rpcText = L("menu.rpc.disconnected")
                rpcColor = .systemOrange
            }
        }
        let rpcItem = NSMenuItem(title: rpcText, action: nil, keyEquivalent: "")
        rpcItem.isEnabled = false
        rpcItem.attributedTitle = NSAttributedString(
            string: rpcText,
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: rpcColor]
        )
        menu.addItem(rpcItem)

        if status?.automationDenied == true {
            let auth = NSMenuItem(
                title: L("menu.authorize_music"),
                action: #selector(openAutomationSettings),
                keyEquivalent: ""
            )
            auth.target = self
            menu.addItem(auth)
        }

        if let error = status?.lastError, status?.automationDenied != true {
            let errorItem = NSMenuItem(
                title: LF("menu.error_format", error),
                action: nil,
                keyEquivalent: ""
            )
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        let enabled = NSMenuItem(
            title: L("menu.enable"),
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabled.target = self
        enabled.state = (status?.enabled ?? true) ? .on : .off
        menu.addItem(enabled)

        let login = NSMenuItem(
            title: L("menu.launch_at_login"),
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        login.target = self
        login.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(login)

        let settings = NSMenuItem(
            title: L("menu.settings"),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let portal = NSMenuItem(
            title: L("menu.portal"),
            action: #selector(openDiscordPortal),
            keyEquivalent: ""
        )
        portal.target = self
        menu.addItem(portal)

        menu.addItem(.separator())

        let music = NSMenuItem(
            title: L("menu.open_music"),
            action: #selector(openMusic),
            keyEquivalent: ""
        )
        music.target = self
        menu.addItem(music)

        let log = NSMenuItem(
            title: L("menu.open_log"),
            action: #selector(openLog),
            keyEquivalent: ""
        )
        log.target = self
        menu.addItem(log)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: L("menu.quit"),
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func showAlreadyRunningAlert() {
        let previousPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }

        let alert = NSAlert()
        alert.messageText = L("alert.already_running.title")
        alert.informativeText = L("alert.already_running.message")
        alert.addButton(withTitle: L("common.ok"))
        alert.runModal()

        if settingsController?.window?.isVisible != true {
            NSApp.setActivationPolicy(previousPolicy)
        }
    }

    @objc private func toggleEnabled() {
        let newValue = !(lastStatus?.enabled ?? Preferences.shared.enabled)
        Preferences.shared.enabled = newValue
        engine.preferencesDidChange()
    }

    @objc private func toggleLogin() {
        let desired = !LaunchAtLogin.isEnabled
        if !LaunchAtLogin.setEnabled(desired) {
            let alert = NSAlert()
            alert.messageText = L("alert.login.title")
            alert.informativeText = L("alert.login.message")
            alert.runModal()
            return
        }
        Preferences.shared.launchAtLogin = desired
        if let status = lastStatus {
            settingsController?.update(status: status)
        }
    }

    @objc private func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController(engine: engine)
        }
        settingsController?.present()
        if let status = lastStatus {
            settingsController?.update(status: status)
        }
    }

    @objc private func copyTrackInfo() {
        guard let track = lastStatus?.nowPlaying, track.hasTrack else { return }
        var lines = [track.title]
        if !track.artist.isEmpty { lines.append(track.artist) }
        if !track.album.isEmpty { lines.append(track.album) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: " — "), forType: .string)
    }

    @objc private func openCurrentTrack() {
        if let url = lastStatus?.artwork?.trackURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openDiscordPortal() {
        let id = Preferences.shared.clientID
        if let url = URL(string: "https://discord.com/developers/applications/\(id)/rich-presence/assets") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openMusic() {
        if let url = URL(string: "music://") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: Log.path))
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func systemDidWake(_ notification: Notification) {
        engine.systemDidWake()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
