import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = StateStore()
    private lazy var touchBarController = TouchBarController(store: store)

    private var statusItem: NSStatusItem!
    private var statusSummaryItem: NSMenuItem!
    private var toggleBarItem: NSMenuItem!
    private var onlyFocusItem: NSMenuItem!
    private var autoShowItem: NSMenuItem!
    private var popOnChangeItem: NSMenuItem!
    private var ecoAnimItem: NSMenuItem!
    private var soundItem: NSMenuItem!
    private var runImmediatelyItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBarMenu()

        store.onChange = { [weak self] in
            self?.syncAll()
        }
        store.onTurnFinished = { [weak self] conv in
            self?.handleTurnFinished(conv)
        }
        touchBarController.onModalStateChanged = { [weak self] in
            self?.refreshMenuState()
        }

        syncAll()
    }

    func applicationWillTerminate(_ notification: Notification) {
        touchBarController.teardown()
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = TouchBarController.tabMascotIcon()
        }

        let menu = NSMenu()
        menu.delegate = self

        statusSummaryItem = NSMenuItem(title: "Antigravity fermé — en veille", action: nil, keyEquivalent: "")
        statusSummaryItem.isEnabled = false
        menu.addItem(statusSummaryItem)

        menu.addItem(.separator())

        toggleBarItem = NSMenuItem(title: "Ouvrir la Touch Bar", action: #selector(onToggleTouchBar), keyEquivalent: "")
        toggleBarItem.target = self
        menu.addItem(toggleBarItem)

        onlyFocusItem = NSMenuItem(title: "Afficher uniquement sur Antigravity", action: #selector(onToggleOnlyFocus), keyEquivalent: "")
        onlyFocusItem.target = self
        menu.addItem(onlyFocusItem)

        autoShowItem = NSMenuItem(title: "Ouvrir auto dans Antigravity", action: #selector(onToggleAutoShow), keyEquivalent: "")
        autoShowItem.target = self
        menu.addItem(autoShowItem)

        popOnChangeItem = NSMenuItem(title: "Ouvrir quand l'état change", action: #selector(onTogglePopOnChange), keyEquivalent: "")
        popOnChangeItem.target = self
        menu.addItem(popOnChangeItem)

        ecoAnimItem = NSMenuItem(title: "Mode éco CPU (0 % au repos)", action: #selector(onToggleEcoAnim), keyEquivalent: "")
        ecoAnimItem.target = self
        menu.addItem(ecoAnimItem)

        soundItem = NSMenuItem(title: "Son discret en fin de tour", action: #selector(onToggleSound), keyEquivalent: "")
        soundItem.target = self
        menu.addItem(soundItem)

        runImmediatelyItem = NSMenuItem(title: "Exécuter les commandes / immédiatement", action: #selector(onToggleRunImmediately), keyEquivalent: "")
        runImmediatelyItem.target = self
        menu.addItem(runImmediatelyItem)

        launchAtLoginItem = NSMenuItem(title: "Lancer au démarrage du Mac", action: #selector(onToggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let previewMenu = NSMenu()
        let previews: [(String, BuddyMood, BuddyActivity, Bool)] = [
            ("Réflexion", .working, .think, false),
            ("Commande terminal", .working, .command, false),
            ("Lecture de fichiers", .working, .read, false),
            ("Édition de code", .working, .write, false),
            ("Recherche", .working, .search, false),
            ("Navigation web", .working, .web, false),
            ("Sous-agents", .working, .agent, false),
            ("Terminé (célébration)", .done, .think, false),
            ("Attention / Erreur", .waiting, .think, true),
        ]
        for (idx, p) in previews.enumerated() {
            let item = NSMenuItem(title: p.0, action: #selector(onPreview(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            previewMenu.addItem(item)
        }
        let previewRoot = NSMenuItem(title: "Aperçu des animations", action: nil, keyEquivalent: "")
        menu.setSubmenu(previewMenu, for: previewRoot)
        menu.addItem(previewRoot)

        menu.addItem(.separator())

        let focusItem = NSMenuItem(title: "Afficher Antigravity", action: #selector(onFocusAntigravity), keyEquivalent: "")
        focusItem.target = self
        menu.addItem(focusItem)

        let newConvItem = NSMenuItem(title: "Nouvelle conversation hors projet (⌘⇧K)", action: #selector(onNewConvPicker), keyEquivalent: "")
        newConvItem.target = self
        menu.addItem(newConvItem)

        let uninstallItem = NSMenuItem(title: "Désinstaller proprement…", action: #selector(onUninstall), keyEquivalent: "")
        uninstallItem.target = self
        menu.addItem(uninstallItem)

        let quitItem = NSMenuItem(title: "Quitter Antigravity Buddy", action: #selector(onQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenuState()
    }

    private func syncAll() {
        touchBarController.syncWithState()
        refreshMenuState()
    }

    private func refreshMenuState() {
        let running = store.isAntigravityRunning
        let visible = touchBarController.shouldDisplayTouchBar
        toggleBarItem.isEnabled = visible
        toggleBarItem.title = touchBarController.isModalPresented ? "Fermer la Touch Bar" : "Ouvrir la Touch Bar"

        let sc = touchBarController.currentScene()
        if !running {
            statusSummaryItem.title = "Antigravity fermé — en veille (0 % CPU)"
        } else if !visible {
            statusSummaryItem.title = "En veille hors d'Antigravity (0 % CPU)"
        } else {
            let cleanTitle = sc.title.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            statusSummaryItem.title = sc.subtitle.isEmpty ? cleanTitle : "\(cleanTitle) — \(sc.subtitle)"
        }

        onlyFocusItem.state = BuddySettings.shared.onlyWhenAntigravityFocused ? .on : .off
        autoShowItem.state = BuddySettings.shared.autoShowInAntigravity ? .on : .off
        popOnChangeItem.state = BuddySettings.shared.popOnStatusChange ? .on : .off
        ecoAnimItem.state = BuddySettings.shared.ecoAnimations ? .on : .off
        soundItem.state = BuddySettings.shared.playSoundOnDone ? .on : .off
        runImmediatelyItem.state = BuddySettings.shared.runSlashImmediately ? .on : .off
        launchAtLoginItem.state = BuddySettings.shared.launchAtLogin ? .on : .off
    }

    private func handleTurnFinished(_ conv: ConversationState) {
        guard BuddySettings.shared.playSoundOnDone else { return }
        let soundName = (conv.status == "error") ? NSSound.Name("Basso") : NSSound.Name("Hero")
        NSSound(named: soundName)?.play()
    }

    @objc private func onPreview(_ sender: NSMenuItem) {
        let previews: [(BuddyMood, BuddyActivity, Bool)] = [
            (.working, .think, false),
            (.working, .command, false),
            (.working, .read, false),
            (.working, .write, false),
            (.working, .search, false),
            (.working, .web, false),
            (.working, .agent, false),
            (.done, .think, false),
            (.waiting, .think, true),
        ]
        guard previews.indices.contains(sender.tag) else { return }
        let p = previews[sender.tag]
        touchBarController.startPreview(mood: p.0, activity: p.1, isError: p.2)
    }

    @objc private func onToggleTouchBar() {
        touchBarController.toggleModal(manual: true)
    }

    @objc private func onToggleOnlyFocus() {
        BuddySettings.shared.onlyWhenAntigravityFocused.toggle()
        syncAll()
    }

    @objc private func onToggleAutoShow() {
        BuddySettings.shared.autoShowInAntigravity.toggle()
        syncAll()
    }

    @objc private func onTogglePopOnChange() {
        BuddySettings.shared.popOnStatusChange.toggle()
        refreshMenuState()
    }

    @objc private func onToggleEcoAnim() {
        BuddySettings.shared.ecoAnimations.toggle()
        syncAll()
    }

    @objc private func onToggleSound() {
        BuddySettings.shared.playSoundOnDone.toggle()
        refreshMenuState()
    }

    @objc private func onToggleRunImmediately() {
        BuddySettings.shared.runSlashImmediately.toggle()
        refreshMenuState()
    }

    @objc private func onToggleLaunchAtLogin() {
        BuddySettings.shared.launchAtLogin.toggle()
        refreshMenuState()
    }

    @objc private func onFocusAntigravity() {
        store.focusAntigravity()
    }

    @objc private func onNewConvPicker() {
        touchBarController.triggerNewConversationPicker()
    }

    @objc private func onUninstall() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Désinstaller Antigravity Buddy ?"
        alert.informativeText = """
        Cette action va tout remettre à l'état initial :
        • Retirer l'icône de la Touch Bar et quitter l'app
        • Supprimer /Applications/AntigravityBuddy.app
        • Supprimer le plugin ~/.gemini/config/plugins/antigravity-buddy
        • Supprimer les données temporaires dans Application Support et le lancement automatique

        (Le dossier source dans Documents ne sera pas touché.)
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Désinstaller")
        alert.addButton(withTitle: "Annuler")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        touchBarController.teardown()
        BuddySettings.shared.launchAtLogin = false
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let pluginDir = home.appendingPathComponent(".gemini/config/plugins/antigravity-buddy")
        try? fm.removeItem(at: pluginDir)
        try? fm.removeItem(at: BuddyPaths.appSupportDir)

        let appBundle = Bundle.main.bundleURL
        if appBundle.path == "/Applications/AntigravityBuddy.app" {
            let script = "sleep 0.4; rm -rf '/Applications/AntigravityBuddy.app'"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = ["-c", script]
            try? proc.run()
        }

        NSApp.terminate(nil)
    }

    @objc private func onQuit() {
        touchBarController.teardown()
        NSApp.terminate(nil)
    }
}
