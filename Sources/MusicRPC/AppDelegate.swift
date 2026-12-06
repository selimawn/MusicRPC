import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = PresenceEngine()
    private var statusItem: NSStatusItem!
    private var settingsController: SettingsWindowController?
    private var lastStatus: PresenceEngine.Status?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        engine.onStatus = { [weak self] status in
            guard let self else { return }
            self.lastStatus = status
            self.updateStatusItem(status)
            self.settingsController?.update(status: status)
        }
        engine.start()

        if CommandLine.arguments.contains("--settings") {
            DispatchQueue.main.async { [weak self] in
                self?.openSettings()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        Log.write("MusicRPC launched (bundle: \(Bundle.main.bundlePath))")
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop(clear: true)
        Log.write("MusicRPC terminated")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme?.lowercased() == "musicrpc" }) else { return }
        openSettings()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "MusicRPC")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "MusicRPC"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusItem(_ status: PresenceEngine.Status) {
        statusItem.button?.appearsDisabled = !status.enabled
        var tooltip = "MusicRPC"
        if !status.enabled {
            tooltip += " — désactivée"
        } else if let track = status.nowPlaying, track.hasTrack {
            tooltip += " — \(track.title) — \(track.artist)"
        } else {
            tooltip += " — aucune lecture"
        }
        statusItem.button?.toolTip = tooltip
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = lastStatus

        let header = NSMenuItem(title: "MusicRPC", action: nil, keyEquivalent: "")
        header.attributedTitle = NSAttributedString(
            string: "MusicRPC",
            attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]
        )
        menu.addItem(header)

        if let track = status?.nowPlaying, track.hasTrack {
            let titleItem = NSMenuItem(title: "♪ \(track.title)", action: nil, keyEquivalent: "")
            titleItem.attributedTitle = NSAttributedString(
                string: "♪ \(track.title)",
                attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]
            )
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
                menu.addItem(subtitleItem)
            }
            if track.state == .paused {
                let paused = NSMenuItem(title: "En pause", action: nil, keyEquivalent: "")
                paused.isEnabled = false
                menu.addItem(paused)
            }
        } else {
            let idle = NSMenuItem(title: "Aucune musique en cours", action: nil, keyEquivalent: "")
            idle.isEnabled = false
            menu.addItem(idle)
        }

        menu.addItem(.separator())

        let rpcText: String
        let rpcColor: NSColor
        if status?.enabled == false {
            rpcText = "Rich Presence désactivée"
            rpcColor = .secondaryLabelColor
        } else {
            switch status?.rpcState ?? .disconnected {
            case .ready:
                rpcText = "● Connecté à Discord"
                rpcColor = .systemGreen
            case .connecting:
                rpcText = "○ Connexion à Discord…"
                rpcColor = .systemOrange
            case .disconnected:
                rpcText = "○ Discord introuvable"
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
                title: "Autoriser l'accès à Musique…",
                action: #selector(openAutomationSettings),
                keyEquivalent: ""
            )
            auth.target = self
            menu.addItem(auth)
        }

        if let error = status?.lastError, status?.automationDenied != true {
            let errorItem = NSMenuItem(title: "Erreur : \(error)", action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        let enabled = NSMenuItem(
            title: "Activer la Rich Presence",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabled.target = self
        enabled.state = (status?.enabled ?? true) ? .on : .off
        menu.addItem(enabled)

        let login = NSMenuItem(
            title: "Lancer au démarrage",
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        login.target = self
        login.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(login)

        let settings = NSMenuItem(
            title: "Réglages…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let portal = NSMenuItem(
            title: "Portail Discord…",
            action: #selector(openDiscordPortal),
            keyEquivalent: ""
        )
        portal.target = self
        menu.addItem(portal)

        menu.addItem(.separator())

        let music = NSMenuItem(
            title: "Ouvrir Apple Music",
            action: #selector(openMusic),
            keyEquivalent: ""
        )
        music.target = self
        menu.addItem(music)

        let log = NSMenuItem(
            title: "Ouvrir le journal",
            action: #selector(openLog),
            keyEquivalent: ""
        )
        log.target = self
        menu.addItem(log)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quitter MusicRPC",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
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
            alert.messageText = "Impossible de modifier le démarrage automatique"
            alert.informativeText = "Copie MusicRPC.app dans /Applications, puis réessaie."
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