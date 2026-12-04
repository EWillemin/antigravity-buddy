import Cocoa
import QuartzCore

// Adapted from Claude Buddy main.swift (MIT License, Copyright (c) 2026 Janelle Tan)

final class TouchBarMascotView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private let store: StateStore
    private let compact: Bool
    private let sceneProvider: () -> BuddyScene

    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    private var swallowTap = false
    var detailsUntil: Double = 0

    var showingDetails: Bool { !compact && CACurrentMediaTime() < detailsUntil }
    func toggleDetails() {
        detailsUntil = showingDetails ? 0 : CACurrentMediaTime() + 15
        needsDisplay = true
    }

    /// Calibrated for 13" MacBook Pro (MacBookPro15,2):
    /// 56 (esc) + 8 + 359 (pageHost) + 8 + 32 (+) + 8 + 100 (nav) = 571 pt <= 575 pt available on 13".
    static let fullWidth: CGFloat = {
        if let w = UserDefaults.standard.object(forKey: "pageWidth") as? Double, w >= 300 {
            return CGFloat(w)
        }
        return smallTouchBar ? 359 : 444
    }()

    static var smallTouchBar: Bool {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        let model = String(cString: buf)
        return ["MacBookPro13,2", "MacBookPro13,1", "MacBookPro14,2", "MacBookPro15,2", "MacBookPro15,4",
                "MacBookPro16,2", "MacBookPro16,3", "MacBookPro17,1", "Mac14,7"].contains(model)
    }

    init(store: StateStore, compact: Bool, sceneProvider: @escaping () -> BuddyScene) {
        self.store = store
        self.compact = compact
        self.sceneProvider = sceneProvider
        super.init(frame: NSRect(x: 0, y: 0, width: compact ? 46 : Self.fullWidth, height: 30))
        wantsLayer = true

        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = .direct
        addGestureRecognizer(tap)

        let hold = NSPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.allowedTouchTypes = .direct
        hold.minimumPressDuration = 0.45
        addGestureRecognizer(hold)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: compact ? 46 : Self.fullWidth, height: 30) }

    @objc private func tapped(_ g: NSClickGestureRecognizer) {
        if swallowTap { swallowTap = false; return }
        onTap?()
    }

    @objc private func held(_ g: NSPressGestureRecognizer) {
        guard g.state == .began else { return }
        swallowTap = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.swallowTap = false }
        onLongPress?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let sc = sceneProvider()
        if sc.mood == .waiting {
            let k = 0.5 + 0.5 * sin(sc.t * 2 * .pi / 1.2)
            let alpha = sc.t < 10 ? 0.14 + 0.20 * k : 0.06 + 0.08 * k
            let rgbColor: CGColor = sc.isError
                ? CGColor(srgbRed: 0.95, green: 0.28, blue: 0.26, alpha: CGFloat(alpha))
                : CGColor(srgbRed: 1.0, green: 0.55, blue: 0.15, alpha: CGFloat(alpha))
            c.setFillColor(rgbColor)
            c.fill(bounds)
        }
        if showingDetails {
            MascotRenderer.draw(c, bounds: NSRect(x: 0, y: 0, width: 46, height: bounds.height), scene: sc, compact: true)
            DetailsRenderer.draw(c, bounds: bounds, store: store)
        } else if compact {
            MascotRenderer.draw(c, bounds: bounds, scene: sc, compact: true)
        } else {
            MascotRenderer.draw(c, bounds: bounds, scene: sc, compact: false)
        }
    }
}

private final class FirstClickSegmentedControl: NSSegmentedControl {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class TouchBarController: NSObject, NSTouchBarDelegate {
    enum Page: Int { case status, commands, stats }

    private let trayID = NSTouchBarItem.Identifier("com.kiki.antigravitybuddy.tray")
    private let escID = NSTouchBarItem.Identifier("com.kiki.antigravitybuddy.esc")
    private let mainID = NSTouchBarItem.Identifier("com.kiki.antigravitybuddy.main")
    private let newConvID = NSTouchBarItem.Identifier("com.kiki.antigravitybuddy.newconv")
    private let navID = NSTouchBarItem.Identifier("com.kiki.antigravitybuddy.nav")
    private static let escWidth: CGFloat = 56
    private static let newConvWidth: CGFloat = 32
    private static let navWidth: CGFloat = 100

    private let store: StateStore
    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private var trayView: TouchBarMascotView!
    private var fullView: TouchBarMascotView!
    private var commandsPage: CommandsPage!
    private var statsView: StatsView!
    private var pageHost = NSView()
    private var nav: FirstClickSegmentedControl!
    private var escButton: NSButton!
    private var newConvButton: NSButton!

    private(set) var currentPage: Page = .status
    private(set) var isModalPresented = false
    private var isTrayInstalled = false
    private var steppedAside = false
    private var userMinimizedInFocus = false
    private var animTimer: DispatchSourceTimer?
    private var animStart = CACurrentMediaTime()
    private var lastMoodKey: String = ""
    private var lastScreenshotCheck: Double = 0
    private var previewState: (mood: BuddyMood, activity: BuddyActivity, isError: Bool, until: Double)?

    var onModalStateChanged: (() -> Void)?

    init(store: StateStore) {
        self.store = store
        super.init()
        setupViews()
    }

    deinit {
        teardown()
    }

    private func setupViews() {
        let titleFont = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        let verbs = ["Réflexion", "Exécution", "Lecture", "Édition", "Recherche", "Navigation", "Sous-agents", "Analyse"]
        MascotRenderer.workingTitleWidth = verbs
            .map { NSAttributedString(string: $0 + "...", attributes: [.font: titleFont]).size().width }
            .max() ?? 86

        escButton = NSButton(title: "esc", target: self, action: #selector(onEscapeTapped))
        escButton.bezelStyle = .rounded
        escButton.bezelColor = NSColor(calibratedWhite: 0.24, alpha: 1)
        escButton.contentTintColor = .white
        escButton.font = .systemFont(ofSize: 13.5, weight: .regular)
        escButton.translatesAutoresizingMaskIntoConstraints = false
        escButton.widthAnchor.constraint(equalToConstant: Self.escWidth).isActive = true
        escButton.heightAnchor.constraint(equalToConstant: 30).isActive = true

        newConvButton = NSButton(title: "+", target: self, action: #selector(onNewConvTapped))
        newConvButton.bezelStyle = .rounded
        newConvButton.bezelColor = NSColor(calibratedWhite: 0.22, alpha: 1)
        newConvButton.contentTintColor = .white
        newConvButton.font = .systemFont(ofSize: 17, weight: .regular)
        newConvButton.translatesAutoresizingMaskIntoConstraints = false
        newConvButton.widthAnchor.constraint(equalToConstant: Self.newConvWidth).isActive = true
        newConvButton.heightAnchor.constraint(equalToConstant: 30).isActive = true

        fullView = TouchBarMascotView(store: store, compact: false) { [weak self] in
            self?.currentScene() ?? BuddyScene(mood: .idle, t: 0, title: "Prêt", subtitle: "")
        }
        fullView.widthAnchor.constraint(equalToConstant: TouchBarMascotView.fullWidth).isActive = true

        trayView = TouchBarMascotView(store: store, compact: true) { [weak self] in
            self?.currentScene() ?? BuddyScene(mood: .idle, t: 0, title: "Prêt", subtitle: "")
        }
        trayView.widthAnchor.constraint(equalToConstant: 46).isActive = true

        trayView.onTap = { [weak self] in
            self?.userMinimizedInFocus = false
            self?.toggleModal(manual: true)
        }
        trayView.onLongPress = { [weak self] in
            guard let self else { return }
            self.userMinimizedInFocus = false
            self.presentModal()
            self.setPage(.status)
            self.fullView.detailsUntil = CACurrentMediaTime() + 15
            self.redrawVisibleViews()
        }
        fullView.onTap = { [weak self] in self?.store.focusAntigravity() }
        fullView.onLongPress = { [weak self] in self?.fullView.toggleDetails() }

        commandsPage = CommandsPage(frame: .zero)
        commandsPage.onPick = { [weak self] cmd in self?.sendCommand(cmd) }

        statsView = StatsView(store: store) { [weak self] in
            self?.currentScene() ?? BuddyScene(mood: .idle, t: 0, title: "Prêt", subtitle: "")
        }

        pageHost.translatesAutoresizingMaskIntoConstraints = false
        pageHost.widthAnchor.constraint(equalToConstant: TouchBarMascotView.fullWidth).isActive = true
        pageHost.heightAnchor.constraint(equalToConstant: 30).isActive = true
        for v in [fullView!, commandsPage!, statsView!] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            pageHost.addSubview(v)
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
                v.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
                v.topAnchor.constraint(equalTo: pageHost.topAnchor),
                v.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),
            ])
        }

        nav = FirstClickSegmentedControl(labels: ["", "/", ""], trackingMode: .selectOne, target: self, action: #selector(navChanged(_:)))
        nav.setImage(Self.tabMascotIcon(), forSegment: 0)
        nav.setLabel("/", forSegment: 1)
        if let chart = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Stats") {
            nav.setImage(chart, forSegment: 2)
        } else {
            nav.setLabel("Stats", forSegment: 2)
        }
        nav.font = .systemFont(ofSize: 16, weight: .semibold)
        for i in 0..<3 { nav.setWidth((Self.navWidth - 8) / 3, forSegment: i) }
        nav.widthAnchor.constraint(equalToConstant: Self.navWidth).isActive = true

        setPage(.status)
    }

    var shouldDisplayTouchBar: Bool {
        if previewState != nil { return true }
        guard store.isAntigravityRunning else { return false }
        if BuddySettings.shared.onlyWhenAntigravityFocused {
            return store.isAntigravityFrontmost
        }
        return true
    }

    func syncWithState() {
        if !store.isAntigravityFrontmost {
            userMinimizedInFocus = false
        }

        let key = moodKey()
        if key != lastMoodKey {
            lastMoodKey = key
            animStart = CACurrentMediaTime()
            if BuddySettings.shared.popOnStatusChange && shouldDisplayTouchBar {
                userMinimizedInFocus = false
                presentModal()
            }
        }

        guard shouldDisplayTouchBar else {
            dismissModal(hard: true)
            removeTrayIfNeeded()
            stopTimer()
            return
        }

        installTrayIfNeeded()

        if BuddySettings.shared.autoShowInAntigravity && store.isAntigravityFrontmost && !userMinimizedInFocus && !steppedAside {
            presentModal()
        } else if BuddySettings.shared.autoShowInAntigravity && !store.isAntigravityFrontmost && previewState == nil {
            dismissModal(hard: false)
        }

        if currentPage == .commands && isModalPresented {
            commandsPage.setCommands(AntigravityCommands.load(workspacePath: store.activeWorkspacePath))
        }

        updateAnimationCadence()
        redrawVisibleViews()
    }

    func toggleModal(manual: Bool = true) {
        if isModalPresented {
            if manual && store.isAntigravityFrontmost {
                userMinimizedInFocus = true
            }
            dismissModal(hard: false)
        } else {
            if manual {
                userMinimizedInFocus = false
            }
            presentModal()
        }
    }

    func presentModal() {
        guard shouldDisplayTouchBar else { return }
        guard !isModalPresented else { return }
        installTrayIfNeeded()

        if bar == nil {
            let tb = NSTouchBar()
            tb.delegate = self
            tb.defaultItemIdentifiers = [escID, mainID, newConvID, navID]
            bar = tb
        }

        _ = ABSetSystemModalShowsCloseBox(false)
        if let bar, ABPresentSystemModalTouchBar(bar, trayID) {
            isModalPresented = true
            if currentPage == .commands {
                commandsPage.setCommands(AntigravityCommands.load(workspacePath: store.activeWorkspacePath))
            }
            updateAnimationCadence()
            redrawVisibleViews()
            onModalStateChanged?()
        }
    }

    func dismissModal(hard: Bool = false) {
        guard isModalPresented, let bar else { return }
        if hard {
            _ = ABDismissSystemModalTouchBar(bar)
        } else {
            _ = ABMinimizeSystemModalTouchBar(bar)
        }
        isModalPresented = false
        updateAnimationCadence()
        onModalStateChanged?()
    }

    func startPreview(mood: BuddyMood, activity: BuddyActivity = .think, isError: Bool = false) {
        previewState = (mood, activity, isError, CACurrentMediaTime() + 10.0)
        animStart = CACurrentMediaTime()
        setPage(.status)
        presentModal()
        updateAnimationCadence()
        redrawVisibleViews()
    }

    func teardown() {
        stopTimer()
        dismissModal(hard: true)
        removeTrayIfNeeded()
    }

    // MARK: - NSTouchBarDelegate & Pages

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        let item = NSCustomTouchBarItem(identifier: identifier)
        switch identifier {
        case escID:
            item.view = escButton
        case mainID:
            item.view = pageHost
        case newConvID:
            item.view = newConvButton
        case navID:
            item.view = nav
        default:
            return nil
        }
        return item
    }

    func setPage(_ p: Page) {
        currentPage = p
        fullView.isHidden = (p != .status)
        commandsPage.isHidden = (p != .commands)
        statsView.isHidden = (p != .stats)
        nav.selectedSegment = p.rawValue
        if p == .commands {
            commandsPage.setCommands(AntigravityCommands.load(workspacePath: store.activeWorkspacePath))
        }
        updateAnimationCadence()
        redrawVisibleViews()
    }

    @objc private func navChanged(_ sender: NSSegmentedControl) {
        setPage(Page(rawValue: sender.selectedSegment) ?? .status)
    }

    @objc private func onEscapeTapped() {
        guard KeyTyper.allowed else {
            KeyTyper.requestAccess()
            setPage(.commands)
            commandsPage.toast("Autorisez Accessibilité dans Réglages pour la touche esc", seconds: 4.5)
            return
        }
        KeyTyper.pressKeyImmediate(53)
    }

    @objc func triggerNewConversationPicker() {
        onNewConvTapped()
    }

    @objc private func onNewConvTapped() {
        guard KeyTyper.allowed else {
            KeyTyper.requestAccess()
            setPage(.commands)
            commandsPage.toast("Autorisez Accessibilité dans Réglages pour ⌘⇧K", seconds: 4.5)
            return
        }
        store.focusAntigravity()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            // Cmd+Shift+K (virtual key 40 = 'K' on both AZERTY and QWERTY) opens project picker / Outside of Project.
            KeyTyper.pressKeyImmediate(40, flags: [.maskCommand, .maskShift])
        }
    }

    private func sendCommand(_ cmd: SlashCommandItem) {
        guard KeyTyper.allowed else {
            KeyTyper.requestAccess()
            commandsPage.toast("Autorisez Accessibilité dans Réglages, puis retapez", seconds: 4.5)
            return
        }
        guard store.isAntigravityRunning else {
            commandsPage.toast("Ouvrez d'abord Antigravity")
            return
        }

        let text = "/\(cmd.name) "
        let run = BuddySettings.shared.runSlashImmediately
        store.focusAntigravity()

        func attempt(_ tries: Int) {
            if let front = NSWorkspace.shared.frontmostApplication, StateStore.matchesAntigravity(front) {
                DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 0 ? 0.05 : 0.15)) { [weak self] in
                    KeyTyper.type(text, pressReturn: run) {
                        self?.commandsPage.toast(run ? "Exécuté : /\(cmd.name)" : "Saisi /\(cmd.name) dans Antigravity")
                    }
                }
            } else if tries < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { attempt(tries + 1) }
            } else {
                commandsPage.toast("Impossible de basculer vers Antigravity")
            }
        }
        attempt(0)
    }

    // MARK: - Control Strip & Adaptive Timer

    private func installTrayIfNeeded() {
        guard !isTrayInstalled else { return }
        let item = NSCustomTouchBarItem(identifier: trayID)
        item.view = trayView
        trayItem = item
        if ABAddSystemTrayItem(item) {
            _ = ABSetControlStripPresence(trayID, true)
            isTrayInstalled = true
        }
    }

    private func removeTrayIfNeeded() {
        guard isTrayInstalled, let item = trayItem else { return }
        _ = ABSetControlStripPresence(trayID, false)
        _ = ABRemoveSystemTrayItem(item)
        trayItem = nil
        isTrayInstalled = false
    }

    /// Adaptive CPU-friendly cadence: 15 fps during active work/celebration/preview, 0 fps when idle or unfocused.
    private func updateAnimationCadence() {
        let now = CACurrentMediaTime()
        if let p = previewState, now >= p.until {
            previewState = nil
        }

        let active = (previewState != nil)
            || (store.primaryConversation?.isRunning == true)
            || store.isCelebratingFinish
            || (store.primaryConversation?.status == "error" && isModalPresented)

        let needsLoop: Bool
        let interval: TimeInterval
        if !shouldDisplayTouchBar {
            needsLoop = false
            interval = 1.0
        } else if active {
            needsLoop = true
            interval = 1.0 / 15.0
        } else if !BuddySettings.shared.ecoAnimations && (isModalPresented || isTrayInstalled) {
            needsLoop = true
            interval = 1.0 / 15.0
        } else {
            needsLoop = false
            interval = 1.0
        }

        if !needsLoop {
            stopTimer()
            return
        }

        if animTimer == nil {
            startTimer(interval: interval)
        }
    }

    private func startTimer(interval: TimeInterval) {
        stopTimer()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            self?.tickFrame()
        }
        timer.resume()
        animTimer = timer
    }

    private func stopTimer() {
        animTimer?.cancel()
        animTimer = nil
    }

    private func tickFrame() {
        if let p = previewState, CACurrentMediaTime() >= p.until {
            previewState = nil
            if !shouldDisplayTouchBar {
                dismissModal(hard: true)
                removeTrayIfNeeded()
                stopTimer()
                onModalStateChanged?()
                return
            }
            updateAnimationCadence()
        }
        if isModalPresented {
            checkScreenshotOverlay()
        }
        redrawVisibleViews()
    }

    private func redrawVisibleViews() {
        if isTrayInstalled {
            trayView.needsDisplay = true
        }
        guard isModalPresented else { return }
        switch currentPage {
        case .status: fullView.needsDisplay = true
        case .stats: statsView.needsDisplay = true
        case .commands: break
        }
    }

    private func checkScreenshotOverlay() {
        let now = CACurrentMediaTime()
        guard now - lastScreenshotCheck >= 0.8 else { return }
        lastScreenshotCheck = now

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return
        }
        let on = list.contains { w in
            let name = (w[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            return name.contains("screencapture") || name == "screenshot"
        }
        if on && !steppedAside {
            steppedAside = true
            dismissModal(hard: false)
        } else if !on && steppedAside {
            steppedAside = false
            if BuddySettings.shared.autoShowInAntigravity && shouldDisplayTouchBar && !userMinimizedInFocus {
                presentModal()
            }
        }
    }

    // MARK: - Scene Construction

    private func moodKey() -> String {
        guard let conv = store.primaryConversation else { return "idle" }
        return "\(conv.id):\(conv.status):\(conv.currentTool ?? "")"
    }

    func currentScene() -> BuddyScene {
        let nowMedia = CACurrentMediaTime()
        let t = nowMedia - animStart

        if let p = previewState, nowMedia < p.until {
            return previewScene(p, t: t)
        }

        let conv = store.primaryConversation
        guard let conv else {
            let night = isNight()
            return BuddyScene(
                mood: .idle,
                t: t,
                title: night ? "Dodo" : "Prêt",
                subtitle: night ? "En attente de prompt · zzz" : "En attente de prompt",
                night: night
            )
        }

        let projectSuffix = conv.projectName.map { proj in
            let branch = store.gitBranch.map { " (\($0))" } ?? ""
            return " · \(proj)\(branch)"
        } ?? ""

        switch conv.status {
        case "thinking", "tool":
            let act: BuddyActivity = (conv.status == "thinking") ? .think : BuddyActivity.from(tool: conv.currentTool ?? "")
            let secs = max(0, Date().timeIntervalSince1970 - (conv.turnStartedAt ?? Date().timeIntervalSince1970))
            let dots = String(repeating: ".", count: Int(t * 2.5) % 4)
            let verb = titleVerb(for: act)
            let toolPart = (conv.status == "tool" && conv.currentTool != nil)
                ? (conv.currentToolDetail.map { "\(conv.currentTool!) (\($0))" } ?? conv.currentTool!)
                : "Analyse"
            var sub = "\(toolPart) · \(formatDuration(secs))"
            if store.runningCount > 1 { sub += " · ⚡\(store.runningCount)" }
            else { sub += projectSuffix }

            let limit = DetailsRenderer.contextLimit(for: conv.modelName)
            let isHeavy = conv.contextTokens >= Int(Double(limit) * 0.8) || conv.stepCount >= 25
            return BuddyScene(
                mood: .working,
                t: t,
                title: verb + dots,
                subtitle: sub,
                activity: act,
                workSecs: secs,
                heavy: isHeavy
            )

        case "error":
            return BuddyScene(
                mood: .waiting,
                t: t,
                title: "Attention",
                subtitle: (conv.lastError ?? "Erreur d'exécution") + projectSuffix,
                isError: true
            )

        case "done":
            if store.isCelebratingFinish {
                let dur = conv.turnDurationSeconds ?? 0
                let sub = (dur > 0 ? "Terminé en \(formatDuration(dur))" : "Tour terminé") + projectSuffix
                let cel: BuddyCelebration = (conv.currentTool == "run_command" && (conv.currentToolDetail?.contains("git push") == true)) ? .push : .tests
                return BuddyScene(mood: .done, t: t, title: "Terminé !", subtitle: sub, celebration: cel)
            }
            let night = isNight()
            let sub = (conv.projectName.map { "\($0)\(store.gitBranch.map { " (\($0))" } ?? "")" }) ?? "Prêt pour la suite"
            return BuddyScene(mood: .idle, t: t, title: night ? "Dodo" : "Prêt", subtitle: sub, night: night)

        case "canceled":
            return BuddyScene(mood: .idle, t: t, title: "Annulé", subtitle: "En attente" + projectSuffix)

        default:
            let night = isNight()
            return BuddyScene(mood: .idle, t: t, title: night ? "Dodo" : "Prêt", subtitle: "En attente" + projectSuffix, night: night)
        }
    }

    private func previewScene(_ p: (mood: BuddyMood, activity: BuddyActivity, isError: Bool, until: Double), t: Double) -> BuddyScene {
        switch p.mood {
        case .working:
            return BuddyScene(mood: .working, t: t, title: titleVerb(for: p.activity) + "...", subtitle: "Aperçu · \(formatDuration(t))", activity: p.activity)
        case .waiting:
            return BuddyScene(mood: .waiting, t: t, title: "Attention", subtitle: "Aperçu d'alerte", isError: p.isError)
        case .done:
            return BuddyScene(mood: .done, t: t, title: "Terminé !", subtitle: "Aperçu célébration", celebration: .tests)
        case .idle:
            return BuddyScene(mood: .idle, t: t, title: "Prêt", subtitle: "Aperçu repos")
        }
    }

    private func titleVerb(for act: BuddyActivity) -> String {
        switch act {
        case .think: return "Réflexion"
        case .command: return "Exécution"
        case .read: return "Lecture"
        case .write: return "Édition"
        case .search: return "Recherche"
        case .web: return "Navigation"
        case .agent: return "Sous-agents"
        case .build: return "Travail"
        }
    }

    private func isNight() -> Bool {
        let h = Calendar.current.component(.hour, from: Date())
        return h >= 23 || h < 6
    }

    private func formatDuration(_ s: Double) -> String {
        let total = Int(max(0, s))
        if total < 60 { return "\(total)s" }
        return "\(total / 60)m \(total % 60)s"
    }

    static func tabMascotIcon() -> NSImage {
        NSImage(size: NSSize(width: 24, height: 18), flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            MascotRenderer.draw(c, bounds: rect, scene: BuddyScene(mood: .idle, t: 0, title: "", subtitle: ""), compact: true)
            return true
        }
    }
}
