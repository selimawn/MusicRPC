import AppKit

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsWindowController: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {
    private let engine: PresenceEngine

    private var statusLabel: NSTextField!

    private var enabledCheck: NSButton!
    private var activityPopup: NSPopUpButton!
    private var nameField: NSTextField!
    private var detailsField: NSTextField!
    private var stateField: NSTextField!
    private var timestampsCheck: NSButton!
    private var buttonsCheck: NSButton!
    private var pausedCheck: NSButton!
    private var intervalPopup: NSPopUpButton!
    private var loginCheck: NSButton!

    private var largeImagePopup: NSPopUpButton!
    private var largeTextField: NSTextField!
    private var largeLinkPopup: NSPopUpButton!
    private var smallImagePopup: NSPopUpButton!
    private var smallTextField: NSTextField!
    private var smallLinkPopup: NSPopUpButton!

    private var detailsLinkPopup: NSPopUpButton!
    private var stateLinkPopup: NSPopUpButton!
    private var statusPopup: NSPopUpButton!
    private var clientIDField: NSTextField!
    private var clientIDHint: NSTextField!

    private let intervalValues: [TimeInterval] = [3, 5, 10]
    private let activityOptions: [(String, ActivityKind)] = [
        ("Écoute", .listening),
        ("Joue à", .playing),
    ]
    private let statusOptions: [(String, StatusDisplay)] = [
        ("Rien", .off),
        ("Artiste", .artist),
        ("Titre", .track),
    ]

    init(engine: PresenceEngine) {
        self.engine = engine
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 700),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Réglages MusicRPC"
        window.isReleasedWhenClosed = false
        window.contentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 540, height: 700))
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        super.init(window: window)
        window.delegate = self
        buildUI()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        reload()
        Log.write(
            "Réglages: ouverture window=\(window?.frame ?? .zero) " +
            "content=\(window?.contentView?.frame ?? .zero) " +
            "subviews=\(window?.contentView?.subviews.count ?? 0)"
        )
        NSApp.setActivationPolicy(.regular)
        window?.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.orderFrontRegardless()
        window?.contentView?.layoutSubtreeIfNeeded()
        if let content = window?.contentView {
            let stack = content.subviews.first
            Log.write(
                "Réglages: visible=\(window?.isVisible ?? false) key=\(window?.isKeyWindow ?? false) " +
                "content=\(content.frame) stack=\(stack?.frame ?? .zero) " +
                "arranged=\((stack as? NSStackView)?.arrangedSubviews.count ?? -1)"
            )
        }
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 12
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            mainStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            mainStack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -22),
        ])

        mainStack.addArrangedSubview(makeHeader())

        statusLabel = NSTextField(labelWithString: "…")
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.maximumNumberOfLines = 2
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        mainStack.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        let tabView = NSTabView()
        tabView.translatesAutoresizingMaskIntoConstraints = false
        tabView.addTabViewItem(makeGeneralTab())
        tabView.addTabViewItem(makeImagesTab())
        tabView.addTabViewItem(makeLinksTab())
        mainStack.addArrangedSubview(tabView)
        tabView.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
        tabView.heightAnchor.constraint(equalToConstant: 470).isActive = true

        let note = makeHint("Variables : {name} ou {title}, {artist} ou {author}, {album}, {service}. Après une recompilation ad-hoc, macOS peut redemander l'autorisation de contrôler Musique.")
        note.maximumNumberOfLines = 4
        mainStack.addArrangedSubview(note)
        note.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
    }

    private func makeHeader() -> NSView {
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

        let subtitle = NSTextField(labelWithString: "Rich Presence Apple Music → Discord")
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
        return header
    }

    private func makeTab(title: String, build: (NSStackView) -> Void) -> NSTabViewItem {
        let item = NSTabViewItem(identifier: title)
        item.label = title
        let view = FlippedView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -18),
        ])
        build(stack)
        item.view = view
        return item
    }

    private func makeGeneralTab() -> NSTabViewItem {
        makeTab(title: "Général") { stack in
            enabledCheck = makeCheckbox("Activer la Rich Presence", action: #selector(self.generalChanged))
            stack.addArrangedSubview(enabledCheck)

            activityPopup = makePopup(activityOptions.map { $0.0 }, action: #selector(generalChanged))
            stack.addArrangedSubview(makeRow("Type d'activité", activityPopup))

            nameField = addTextField(
                to: stack,
                label: "Nom affiché (format)",
                value: Preferences.shared.nameString,
                placeholder: "Apple Music"
            )
            detailsField = addTextField(
                to: stack,
                label: "Détails (format)",
                value: Preferences.shared.detailsString,
                placeholder: "{name}"
            )
            stateField = addTextField(
                to: stack,
                label: "État (format)",
                value: Preferences.shared.stateString,
                placeholder: "{artist} · {album}"
            )

            let variablesHint = makeHint("Variables : {name} ou {title}, {artist} ou {author}, {album}, {service}.")
            stack.addArrangedSubview(variablesHint)
            variablesHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            timestampsCheck = makeCheckbox("Afficher la barre de progression", action: #selector(generalChanged))
            buttonsCheck = makeCheckbox("Afficher le bouton « Écouter sur Apple Music »", action: #selector(generalChanged))
            pausedCheck = makeCheckbox("Garder la présence quand la musique est en pause", action: #selector(generalChanged))
            stack.addArrangedSubview(timestampsCheck)
            stack.addArrangedSubview(buttonsCheck)
            stack.addArrangedSubview(pausedCheck)

            intervalPopup = makePopup(["3 secondes", "5 secondes", "10 secondes"], action: #selector(generalChanged))
            stack.addArrangedSubview(makeRow("Rafraîchir toutes les", intervalPopup))

            loginCheck = makeCheckbox("Lancer MusicRPC au démarrage", action: #selector(loginChanged))
            stack.addArrangedSubview(loginCheck)

            let refresh = NSButton(title: "Forcer la mise à jour", target: self, action: #selector(forceRefresh))
            refresh.bezelStyle = .rounded
            let auth = NSButton(title: "Autoriser l'accès à Musique…", target: self, action: #selector(authorizeMusic))
            auth.bezelStyle = .rounded
            let actions = NSStackView(views: [refresh, auth])
            actions.orientation = .horizontal
            actions.spacing = 8
            stack.addArrangedSubview(actions)
        }
    }

    private func makeImagesTab() -> NSTabViewItem {
        makeTab(title: "Images") { stack in
            stack.addArrangedSubview(makeSectionLabel("GRANDE IMAGE"))
            largeImagePopup = makePopup(ImageSource.allCases.map { $0.title }, action: #selector(imageChanged))
            stack.addArrangedSubview(makeRow("Source", largeImagePopup))
            largeTextField = addTextField(
                to: stack,
                label: "Texte (format)",
                value: Preferences.shared.largeTextString,
                placeholder: "{album}"
            )
            largeLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(imageChanged))
            stack.addArrangedSubview(makeRow("Lien au clic", largeLinkPopup))

            _ = makeSeparator(stack: stack)
            stack.addArrangedSubview(makeSectionLabel("PETITE IMAGE (BADGE ROND)"))
            smallImagePopup = makePopup(ImageSource.allCases.map { $0.title }, action: #selector(imageChanged))
            stack.addArrangedSubview(makeRow("Source", smallImagePopup))
            smallTextField = addTextField(
                to: stack,
                label: "Texte (format)",
                value: Preferences.shared.smallTextString,
                placeholder: "{artist}"
            )
            smallLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(imageChanged))
            stack.addArrangedSubview(makeRow("Lien au clic", smallLinkPopup))

            let hint = makeHint("La petite image est le rond en bas à droite de la pochette. Le logo MusicRPC nécessite l'asset « music » uploadé sur le portail Discord.")
            stack.addArrangedSubview(hint)
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            let clearCache = NSButton(
                title: "Vider le cache des pochettes",
                target: self,
                action: #selector(clearArtworkCache)
            )
            clearCache.bezelStyle = .rounded
            stack.addArrangedSubview(clearCache)
        }
    }

    private func makeLinksTab() -> NSTabViewItem {
        makeTab(title: "Liens & ID") { stack in
            stack.addArrangedSubview(makeSectionLabel("LIENS"))
            detailsLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(linksChanged))
            stack.addArrangedSubview(makeRow("Texte des détails", detailsLinkPopup))
            stateLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(linksChanged))
            stack.addArrangedSubview(makeRow("Texte de l'état", stateLinkPopup))
            statusPopup = makePopup(statusOptions.map { $0.0 }, action: #selector(linksChanged))
            stack.addArrangedSubview(makeRow("Dans la liste des membres", statusPopup))

            _ = makeSeparator(stack: stack)
            stack.addArrangedSubview(makeSectionLabel("DISCORD"))

            let idLabel = NSTextField(labelWithString: "Application ID")
            idLabel.font = .systemFont(ofSize: 11, weight: .medium)
            idLabel.textColor = .secondaryLabelColor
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
            stack.addArrangedSubview(clientIDField)
            clientIDField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            clientIDHint = makeHint("L'ID de l'app Discord (discord.com/developers). Celui par défaut fonctionne.")
            clientIDHint.maximumNumberOfLines = 2
            stack.addArrangedSubview(clientIDHint)
            clientIDHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            let portal = NSButton(title: "Portail Discord…", target: self, action: #selector(openDiscordPortal))
            portal.bezelStyle = .rounded
            let reset = NSButton(title: "Réinitialiser les réglages…", target: self, action: #selector(resetPreferences))
            reset.bezelStyle = .rounded
            let actions = NSStackView(views: [portal, reset])
            actions.orientation = .horizontal
            actions.spacing = 8
            stack.addArrangedSubview(actions)

            let note = makeHint("Astuce : si tu utilises encore le plugin AppleMusicRichPresence de Vencord, désactive-le pour éviter deux présences.")
            stack.addArrangedSubview(note)
            note.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func makeSectionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeHint(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .tertiaryLabelColor
        label.maximumNumberOfLines = 3
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    @discardableResult
    private func makeSeparator(stack: NSStackView) -> NSBox {
        let separator = NSBox()
        separator.boxType = .separator
        stack.addArrangedSubview(separator)
        separator.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return separator
    }

    private func makeCheckbox(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.font = .systemFont(ofSize: 13)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    private func makePopup(_ titles: [String], action: Selector) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: titles)
        popup.target = self
        popup.action = action
        popup.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return popup
    }

    private func makeRow(_ title: String, _ control: NSView) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 165).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func addTextField(
        to stack: NSStackView,
        label: String,
        value: String,
        placeholder: String
    ) -> NSTextField {
        let labelView = NSTextField(labelWithString: label)
        labelView.font = .systemFont(ofSize: 11, weight: .medium)
        labelView.textColor = .secondaryLabelColor
        stack.addArrangedSubview(labelView)

        let field = NSTextField(string: value)
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 12)
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.delegate = self
        field.target = self
        field.action = #selector(formatFieldAction)
        stack.addArrangedSubview(field)
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return field
    }

    private func reload() {
        guard enabledCheck != nil else { return }
        let p = Preferences.shared

        enabledCheck.state = p.enabled ? .on : .off
        if let index = activityOptions.firstIndex(where: { $0.1 == p.activityType }) {
            activityPopup.selectItem(at: index)
        }
        nameField.stringValue = p.nameString
        detailsField.stringValue = p.detailsString
        stateField.stringValue = p.stateString
        timestampsCheck.state = p.showTimestamps ? .on : .off
        buttonsCheck.state = p.showButtons ? .on : .off
        pausedCheck.state = p.showWhenPaused ? .on : .off
        if let index = intervalValues.firstIndex(where: { abs($0 - p.pollInterval) < 0.5 }) {
            intervalPopup.selectItem(at: index)
        } else {
            intervalPopup.selectItem(at: 1)
        }
        loginCheck.state = LaunchAtLogin.isEnabled ? .on : .off

        largeImagePopup.selectItem(at: p.largeImageType.rawValue)
        largeTextField.stringValue = p.largeTextString
        largeLinkPopup.selectItem(at: p.largeImageLink.rawValue)
        smallImagePopup.selectItem(at: p.smallImageType.rawValue)
        smallTextField.stringValue = p.smallTextString
        smallLinkPopup.selectItem(at: p.smallImageLink.rawValue)

        detailsLinkPopup.selectItem(at: p.detailsLink.rawValue)
        stateLinkPopup.selectItem(at: p.stateLink.rawValue)
        if let index = statusOptions.firstIndex(where: { $0.1 == p.statusDisplay }) {
            statusPopup.selectItem(at: index)
        }
        clientIDField.stringValue = p.clientID
    }

    private func saveAll() {
        let p = Preferences.shared
        p.enabled = enabledCheck.state == .on
        p.nameString = nameField.stringValue
        p.detailsString = detailsField.stringValue
        p.stateString = stateField.stringValue
        p.showTimestamps = timestampsCheck.state == .on
        p.showButtons = buttonsCheck.state == .on
        p.showWhenPaused = pausedCheck.state == .on

        let intervalIndex = max(0, min(intervalValues.count - 1, intervalPopup.indexOfSelectedItem))
        p.pollInterval = intervalValues[intervalIndex]

        let activityIndex = activityPopup.indexOfSelectedItem
        if activityOptions.indices.contains(activityIndex) {
            p.activityType = activityOptions[activityIndex].1
        }

        p.largeImageType = ImageSource(rawValue: largeImagePopup.indexOfSelectedItem) ?? .album
        p.largeTextString = largeTextField.stringValue
        p.largeImageLink = LinkTarget(rawValue: largeLinkPopup.indexOfSelectedItem) ?? .album

        p.smallImageType = ImageSource(rawValue: smallImagePopup.indexOfSelectedItem) ?? .artist
        p.smallTextString = smallTextField.stringValue
        p.smallImageLink = LinkTarget(rawValue: smallLinkPopup.indexOfSelectedItem) ?? .artist

        p.detailsLink = LinkTarget(rawValue: detailsLinkPopup.indexOfSelectedItem) ?? .album
        p.stateLink = LinkTarget(rawValue: stateLinkPopup.indexOfSelectedItem) ?? .artist

        let statusIndex = statusPopup.indexOfSelectedItem
        if statusOptions.indices.contains(statusIndex) {
            p.statusDisplay = statusOptions[statusIndex].1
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

    @objc private func generalChanged() {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func imageChanged() {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func linksChanged() {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func formatFieldAction() {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func loginChanged() {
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

    @objc private func clientIDAction() {
        validateClientID()
    }

    @objc private func forceRefresh() {
        engine.refresh()
    }

    @objc private func clearArtworkCache() {
        engine.clearArtworkCache()
    }

    @objc private func authorizeMusic() {
        engine.requestMusicAccess()
    }

    @objc private func openDiscordPortal() {
        let id = Preferences.shared.clientID
        if let url = URL(string: "https://discord.com/developers/applications/\(id)/rich-presence/assets") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func resetPreferences() {
        let alert = NSAlert()
        alert.messageText = "Réinitialiser les réglages ?"
        alert.informativeText = "Les formats, images, liens et options reviennent aux valeurs par défaut. L'ID Discord et le lancement au démarrage ne changent pas."
        alert.addButton(withTitle: "Réinitialiser")
        alert.addButton(withTitle: "Annuler")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Preferences.shared.reset()
        reload()
        engine.preferencesDidChange()
        engine.refresh()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === clientIDField {
            validateClientID()
        } else {
            saveAll()
            engine.preferencesDidChange()
        }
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
        clientIDHint.stringValue = "L'ID de l'app Discord (discord.com/developers). Celui par défaut fonctionne."
        clientIDHint.textColor = .tertiaryLabelColor
        if Preferences.shared.clientID != value {
            Preferences.shared.clientID = value
            engine.clientIDDidChange()
        }
        saveAll()
        engine.preferencesDidChange()
    }
}