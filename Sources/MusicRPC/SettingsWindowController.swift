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
    private var showTitleCheck: NSButton!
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

    init(engine: PresenceEngine) {
        self.engine = engine
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 760),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("settings.window_title")
        window.isReleasedWhenClosed = false
        window.contentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 540, height: 760))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.minSize = NSSize(width: 520, height: 620)
        window.styleMask.insert(.resizable)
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
        NSApp.setActivationPolicy(.regular)
        window?.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeKeyAndOrderFront(nil)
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
            mainStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
        ])

        mainStack.addArrangedSubview(makeHeader())

        statusLabel = NSTextField(labelWithString: "…")
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.maximumNumberOfLines = 3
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
        tabView.heightAnchor.constraint(greaterThanOrEqualToConstant: 420).isActive = true
        tabView.setContentHuggingPriority(.defaultLow, for: .vertical)
        tabView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let note = makeHint(L("settings.footer_hint"))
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

        let subtitle = NSTextField(labelWithString: L("settings.subtitle"))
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
        view.translatesAutoresizingMaskIntoConstraints = false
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
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18),
        ])
        build(stack)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.documentView = view
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            view.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            view.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        item.view = scroll
        return item
    }

    private func makeGeneralTab() -> NSTabViewItem {
        makeTab(title: L("settings.tab.general")) { stack in
            enabledCheck = makeCheckbox(L("settings.enable"), action: #selector(self.generalChanged(_:)))
            stack.addArrangedSubview(enabledCheck)

            activityPopup = makePopup(ActivityKind.allCases.map { $0.title }, action: #selector(generalChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.activity_type"), activityPopup))

            nameField = addTextField(
                to: stack,
                label: L("settings.name_format"),
                value: Preferences.shared.nameString,
                placeholder: "Apple Music"
            )
            detailsField = addTextField(
                to: stack,
                label: L("settings.details_format"),
                value: Preferences.shared.detailsString,
                placeholder: "{name}"
            )
            stateField = addTextField(
                to: stack,
                label: L("settings.state_format"),
                value: Preferences.shared.stateString,
                placeholder: "{artist} · {album}"
            )

            let variablesHint = makeHint(L("settings.variables_hint"))
            stack.addArrangedSubview(variablesHint)
            variablesHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            timestampsCheck = makeCheckbox(L("settings.timestamps"), action: #selector(generalChanged(_:)))
            buttonsCheck = makeCheckbox(L("settings.buttons"), action: #selector(generalChanged(_:)))
            pausedCheck = makeCheckbox(L("settings.paused"), action: #selector(generalChanged(_:)))
            showTitleCheck = makeCheckbox(L("settings.show_title_in_menu_bar"), action: #selector(generalChanged(_:)))
            stack.addArrangedSubview(timestampsCheck)
            stack.addArrangedSubview(buttonsCheck)
            stack.addArrangedSubview(pausedCheck)
            stack.addArrangedSubview(showTitleCheck)

            intervalPopup = makePopup(
                [
                    L("settings.interval.3"),
                    L("settings.interval.5"),
                    L("settings.interval.10"),
                ],
                action: #selector(generalChanged(_:))
            )
            stack.addArrangedSubview(makeRow(L("settings.refresh_every"), intervalPopup))

            loginCheck = makeCheckbox(L("settings.launch_at_login"), action: #selector(loginChanged(_:)))
            stack.addArrangedSubview(loginCheck)

            let refresh = NSButton(title: L("settings.force_refresh"), target: self, action: #selector(forceRefresh(_:)))
            refresh.bezelStyle = .rounded
            let auth = NSButton(title: L("settings.authorize"), target: self, action: #selector(authorizeMusic(_:)))
            auth.bezelStyle = .rounded
            let actions = NSStackView(views: [refresh, auth])
            actions.orientation = .horizontal
            actions.spacing = 8
            stack.addArrangedSubview(actions)
        }
    }

    private func makeImagesTab() -> NSTabViewItem {
        makeTab(title: L("settings.tab.images")) { stack in
            stack.addArrangedSubview(makeSectionLabel(L("settings.large_image")))
            largeImagePopup = makePopup(ImageSource.allCases.map { $0.title }, action: #selector(imageChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.source"), largeImagePopup))
            largeTextField = addTextField(
                to: stack,
                label: L("settings.text_format"),
                value: Preferences.shared.largeTextString,
                placeholder: "{album}"
            )
            largeLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(imageChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.click_link"), largeLinkPopup))

            _ = makeSeparator(stack: stack)
            stack.addArrangedSubview(makeSectionLabel(L("settings.small_image")))
            smallImagePopup = makePopup(ImageSource.allCases.map { $0.title }, action: #selector(imageChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.source"), smallImagePopup))
            smallTextField = addTextField(
                to: stack,
                label: L("settings.text_format"),
                value: Preferences.shared.smallTextString,
                placeholder: "{artist}"
            )
            smallLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(imageChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.click_link"), smallLinkPopup))

            let hint = makeHint(L("settings.small_image_hint"))
            stack.addArrangedSubview(hint)
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            let clearCache = NSButton(
                title: L("settings.clear_cache"),
                target: self,
                action: #selector(clearArtworkCache(_:))
            )
            clearCache.bezelStyle = .rounded
            stack.addArrangedSubview(clearCache)
        }
    }

    private func makeLinksTab() -> NSTabViewItem {
        makeTab(title: L("settings.tab.links")) { stack in
            stack.addArrangedSubview(makeSectionLabel(L("settings.links")))
            detailsLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(linksChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.details_link"), detailsLinkPopup))
            stateLinkPopup = makePopup(LinkTarget.allCases.map { $0.title }, action: #selector(linksChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.state_link"), stateLinkPopup))
            statusPopup = makePopup(StatusDisplay.allCases.map { $0.title }, action: #selector(linksChanged(_:)))
            stack.addArrangedSubview(makeRow(L("settings.member_list"), statusPopup))

            _ = makeSeparator(stack: stack)
            stack.addArrangedSubview(makeSectionLabel(L("settings.discord")))

            let idLabel = NSTextField(labelWithString: L("settings.application_id"))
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
            clientIDField.action = #selector(clientIDAction(_:))
            stack.addArrangedSubview(clientIDField)
            clientIDField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            clientIDHint = makeHint(L("settings.client_id_hint"))
            clientIDHint.maximumNumberOfLines = 2
            stack.addArrangedSubview(clientIDHint)
            clientIDHint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            let portal = NSButton(title: L("settings.portal"), target: self, action: #selector(openDiscordPortal(_:)))
            portal.bezelStyle = .rounded
            let reset = NSButton(title: L("settings.reset"), target: self, action: #selector(resetPreferences(_:)))
            reset.bezelStyle = .rounded
            let actions = NSStackView(views: [portal, reset])
            actions.orientation = .horizontal
            actions.spacing = 8
            stack.addArrangedSubview(actions)

            let note = makeHint(L("settings.vencord_hint"))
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
        field.action = #selector(formatFieldAction(_:))
        stack.addArrangedSubview(field)
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return field
    }

    private func reload() {
        guard enabledCheck != nil else { return }
        let p = Preferences.shared

        enabledCheck.state = p.enabled ? .on : .off
        if let index = ActivityKind.allCases.firstIndex(of: p.activityType) {
            activityPopup.selectItem(at: index)
        }
        nameField.stringValue = p.nameString
        detailsField.stringValue = p.detailsString
        stateField.stringValue = p.stateString
        timestampsCheck.state = p.showTimestamps ? .on : .off
        buttonsCheck.state = p.showButtons ? .on : .off
        pausedCheck.state = p.showWhenPaused ? .on : .off
        showTitleCheck.state = p.showTrackInMenuBar ? .on : .off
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
        if let index = StatusDisplay.allCases.firstIndex(of: p.statusDisplay) {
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
        p.showTrackInMenuBar = showTitleCheck.state == .on

        let intervalIndex = max(0, min(intervalValues.count - 1, intervalPopup.indexOfSelectedItem))
        p.pollInterval = intervalValues[intervalIndex]

        let activityIndex = activityPopup.indexOfSelectedItem
        if ActivityKind.allCases.indices.contains(activityIndex) {
            p.activityType = ActivityKind.allCases[activityIndex]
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
        if StatusDisplay.allCases.indices.contains(statusIndex) {
            p.statusDisplay = StatusDisplay.allCases[statusIndex]
        }
    }

    func update(status: PresenceEngine.Status) {
        guard statusLabel != nil else { return }
        var parts: [String] = []

        if !status.enabled {
            parts.append(L("settings.status.disabled"))
        } else {
            switch status.rpcState {
            case .ready:
                parts.append(L("settings.status.connected"))
            case .connecting:
                parts.append(L("settings.status.connecting"))
            case .disconnected:
                parts.append(L("settings.status.disconnected"))
            }
        }

        if status.automationDenied {
            parts.append(L("settings.status.automation_denied"))
        } else if let track = status.nowPlaying, track.hasTrack {
            parts.append(track.state == .paused ? L("settings.status.paused") : L("settings.status.playing"))
            parts.append("\(track.title) — \(track.artist)")
        } else if status.enabled {
            parts.append(L("settings.status.music_closed"))
        }

        if let error = status.lastError, !status.automationDenied {
            parts.append(LF("settings.error_format", error))
        }

        statusLabel.stringValue = parts.joined(separator: " · ")
        if status.automationDenied {
            statusLabel.textColor = .systemRed
        } else if status.enabled && status.rpcState == .disconnected {
            statusLabel.textColor = .systemOrange
        } else {
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    @objc private func generalChanged(_ sender: Any?) {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func imageChanged(_ sender: Any?) {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func linksChanged(_ sender: Any?) {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func formatFieldAction(_ sender: Any?) {
        saveAll()
        engine.preferencesDidChange()
    }

    @objc private func loginChanged(_ sender: Any?) {
        let desired = loginCheck.state == .on
        guard LaunchAtLogin.setEnabled(desired) else {
            loginCheck.state = desired ? .off : .on
            let alert = NSAlert()
            alert.messageText = L("alert.login.title")
            alert.informativeText = L("alert.login.message")
            alert.runModal()
            return
        }
        Preferences.shared.launchAtLogin = desired
    }

    @objc private func clientIDAction(_ sender: Any?) {
        validateClientID()
    }

    @objc private func forceRefresh(_ sender: Any?) {
        engine.refresh()
    }

    @objc private func clearArtworkCache(_ sender: Any?) {
        engine.clearArtworkCache()
    }

    @objc private func authorizeMusic(_ sender: Any?) {
        engine.requestMusicAccess()
    }

    @objc private func openDiscordPortal(_ sender: Any?) {
        let id = Preferences.shared.clientID
        if let url = URL(string: "https://discord.com/developers/applications/\(id)/rich-presence/assets") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func resetPreferences(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = L("alert.reset.title")
        alert.informativeText = L("alert.reset.message")
        alert.addButton(withTitle: L("alert.reset.confirm"))
        alert.addButton(withTitle: L("alert.reset.cancel"))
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
            clientIDHint.stringValue = L("settings.client_id_invalid")
            clientIDHint.textColor = .systemRed
            return
        }
        clientIDHint.stringValue = L("settings.client_id_hint")
        clientIDHint.textColor = .tertiaryLabelColor
        if Preferences.shared.clientID != value {
            Preferences.shared.clientID = value
            engine.clientIDDidChange()
        }
        saveAll()
        engine.preferencesDidChange()
    }
}