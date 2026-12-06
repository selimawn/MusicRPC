import AppKit

final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    private let engine: PresenceEngine

    private var statusLabel: NSTextField!
    private var clientIDField: NSTextField!
    private var clientIDHint: NSTextField!
    private var artworkCheck: NSButton!
    private var timestampsCheck: NSButton!
    private var buttonsCheck: NSButton!
    private var pausedCheck: NSButton!
    private var intervalPopup: NSPopUpButton!
    private var loginCheck: NSButton!

    init(engine: PresenceEngine) {
        self.engine = engine
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Réglages MusicRPC"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        reload()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -22),
        ])

        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        if icon.image == nil {
            let configuration = NSImage.SymbolConfiguration(pointSize: 42, weight: .medium)
            icon.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
            icon.image?.isTemplate = true
            icon.contentTintColor = .systemRed
        }
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let title = NSTextField(labelWithString: "MusicRPC")
        title.font = .systemFont(ofSize: 24, weight: .bold)

        let subtitle = NSTextField(labelWithString: "Ta musique Apple Music, en direct sur Discord.")
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor

        let titleStack = NSStackView(views: [title, subtitle])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2

        let header = NSStackView(views: [icon, titleStack])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 14
        stack.addArrangedSubview(header)

        statusLabel = NSTextField(labelWithString: "…")
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.maximumNumberOfLines = 2
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        stack.addArrangedSubview(makeSeparator(stack: stack))
        stack.addArrangedSubview(makeSectionLabel("DISCORD"))

        let idLabel = NSTextField(labelWithString: "Application Discord")
        idLabel.font = .systemFont(ofSize: 12, weight: .medium)
        stack.addArrangedSubview(idLabel)

        clientIDField = NSTextField(string: Preferences.shared.clientID)
        clientIDField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        clientIDField.placeholderString = Preferences.defaultClientID
        clientIDField.isEditable = true
        clientIDField.isSelectable = true
        clientIDField.isBezeled = true
        clientIDField.bezelStyle = .roundedBezel
        clientIDField.drawsBackground = true
        clientIDField.delegate = self
        clientIDField.target = self
        clientIDField.action = #selector(clientIDAction)
        clientIDField.widthAnchor.constraint(equalToConstant: 340).isActive = true
        stack.addArrangedSubview(clientIDField)

        clientIDHint = NSTextField(wrappingLabelWithString: "L'ID de l'app créée sur discord.com/developers. Celui par défaut fonctionne.")
        clientIDHint.font = .systemFont(ofSize: 11)
        clientIDHint.textColor = .tertiaryLabelColor
        clientIDHint.maximumNumberOfLines = 2
        clientIDHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.addArrangedSubview(clientIDHint)

        stack.addArrangedSubview(makeSeparator(stack: stack))
        stack.addArrangedSubview(makeSectionLabel("OPTIONS"))

        artworkCheck = makeCheckbox("Afficher la pochette de l'album", action: #selector(toggleArtwork))
        timestampsCheck = makeCheckbox("Afficher la barre de progression", action: #selector(toggleTimestamps))
        buttonsCheck = makeCheckbox("Afficher le bouton « Écouter sur Apple Music »", action: #selector(toggleButtons))
        pausedCheck = makeCheckbox("Garder la présence quand la musique est en pause", action: #selector(togglePaused))

        stack.addArrangedSubview(artworkCheck)
        stack.addArrangedSubview(timestampsCheck)
        stack.addArrangedSubview(buttonsCheck)
        stack.addArrangedSubview(pausedCheck)

        let intervalLabel = NSTextField(labelWithString: "Rafraîchir toutes les")
        intervalLabel.font = .systemFont(ofSize: 13)
        intervalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        intervalPopup.addItems(withTitles: ["3 secondes", "5 secondes", "10 secondes"])
        intervalPopup.target = self
        intervalPopup.action = #selector(intervalChanged)

        let intervalRow = NSStackView(views: [intervalLabel, intervalPopup])
        intervalRow.orientation = .horizontal
        intervalRow.alignment = .centerY
        intervalRow.spacing = 8
        stack.addArrangedSubview(intervalRow)

        loginCheck = makeCheckbox("Lancer MusicRPC au démarrage", action: #selector(toggleLogin))
        stack.addArrangedSubview(loginCheck)

        stack.addArrangedSubview(makeSeparator(stack: stack))

        let refreshButton = NSButton(
            title: "Forcer la mise à jour",
            target: self,
            action: #selector(forceRefresh)
        )
        refreshButton.bezelStyle = .rounded

        let authButton = NSButton(
            title: "Autoriser l'accès à Musique…",
            target: self,
            action: #selector(authorizeMusic)
        )
        authButton.bezelStyle = .rounded

        let buttonsRow = NSStackView(views: [refreshButton, authButton])
        buttonsRow.orientation = .horizontal
        buttonsRow.spacing = 8
        stack.addArrangedSubview(buttonsRow)

        let note = NSTextField(wrappingLabelWithString: "Au premier lancement, macOS demande l'autorisation de contrôler Musique. Après une recompilation de l'app, il peut la redemander.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .tertiaryLabelColor
        note.maximumNumberOfLines = 3
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        note.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.addArrangedSubview(note)
    }

    private func makeSeparator(stack: NSStackView) -> NSBox {
        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return separator
    }

    private func makeSectionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeCheckbox(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.font = .systemFont(ofSize: 13)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    private func reload() {
        guard clientIDField != nil else { return }
        clientIDField.stringValue = Preferences.shared.clientID
        artworkCheck.state = Preferences.shared.showArtwork ? .on : .off
        timestampsCheck.state = Preferences.shared.showTimestamps ? .on : .off
        buttonsCheck.state = Preferences.shared.showButtons ? .on : .off
        pausedCheck.state = Preferences.shared.showWhenPaused ? .on : .off
        loginCheck.state = LaunchAtLogin.isEnabled ? .on : .off
        let interval = Preferences.shared.pollInterval
        if interval <= 4 {
            intervalPopup.selectItem(at: 0)
        } else if interval <= 7 {
            intervalPopup.selectItem(at: 1)
        } else {
            intervalPopup.selectItem(at: 2)
        }
    }

    func update(status: PresenceEngine.Status) {
        guard statusLabel != nil else { return }
        var parts: [String] = []

        if !status.enabled {
            parts.append("Rich Presence désactivée")
        } else {
            switch status.rpcState {
            case .ready:
                parts.append("Connecté à Discord")
            case .connecting:
                parts.append("Connexion à Discord…")
            case .disconnected:
                parts.append("Discord introuvable")
            }
        }

        if status.automationDenied {
            parts.append("accès à Musique refusé")
        } else if let track = status.nowPlaying, track.hasTrack {
            parts.append(track.state == .paused ? "en pause" : "en lecture")
            parts.append("\(track.title) — \(track.artist)")
        } else if status.enabled {
            parts.append("Musique fermée")
        }

        if let error = status.lastError, !status.automationDenied {
            parts.append(error)
        }

        statusLabel.stringValue = parts.joined(separator: " · ")
        statusLabel.toolTip = statusLabel.stringValue
        if status.automationDenied {
            statusLabel.textColor = .systemRed
        } else if status.enabled && status.rpcState == .disconnected {
            statusLabel.textColor = .systemOrange
        } else {
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    @objc private func toggleArtwork() {
        Preferences.shared.showArtwork = artworkCheck.state == .on
        engine.preferencesDidChange()
    }

    @objc private func toggleTimestamps() {
        Preferences.shared.showTimestamps = timestampsCheck.state == .on
        engine.preferencesDidChange()
    }

    @objc private func toggleButtons() {
        Preferences.shared.showButtons = buttonsCheck.state == .on
        engine.preferencesDidChange()
    }

    @objc private func togglePaused() {
        Preferences.shared.showWhenPaused = pausedCheck.state == .on
        engine.preferencesDidChange()
    }

    @objc private func intervalChanged() {
        let values: [TimeInterval] = [3, 5, 10]
        let index = max(0, min(values.count - 1, intervalPopup.indexOfSelectedItem))
        Preferences.shared.pollInterval = values[index]
        engine.preferencesDidChange()
    }

    @objc private func toggleLogin() {
        let desired = loginCheck.state == .on
        guard LaunchAtLogin.setEnabled(desired) else {
            loginCheck.state = desired ? .off : .on
            let alert = NSAlert()
            alert.messageText = "Impossible de modifier le démarrage automatique"
            alert.informativeText = "Copie MusicRPC.app dans /Applications, puis réessaie."
            alert.runModal()
            return
        }
        Preferences.shared.launchAtLogin = desired
    }

    @objc private func forceRefresh() {
        engine.refresh()
    }

    @objc private func authorizeMusic() {
        engine.requestMusicAccess()
    }

    @objc private func clientIDAction() {
        validateClientID()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field === clientIDField else { return }
        validateClientID()
    }

    private func validateClientID() {
        let value = clientIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 15,
              value.count <= 22,
              value.allSatisfy({ $0.isNumber }) else {
            clientIDHint.stringValue = "ID invalide : uniquement des chiffres, 15 à 22 caractères."
            clientIDHint.textColor = .systemRed
            return
        }
        clientIDHint.stringValue = "L'ID de l'app créée sur discord.com/developers. Celui par défaut fonctionne."
        clientIDHint.textColor = .tertiaryLabelColor
        if Preferences.shared.clientID != value {
            Preferences.shared.clientID = value
            engine.clientIDDidChange()
        }
    }
}