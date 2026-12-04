import AppKit
import Foundation

final class StateStore {
    static let antigravityBundleID = "com.google.antigravity"

    private(set) var buddyState: BuddyState = .empty()
    private(set) var isAntigravityRunning: Bool = false
    private(set) var isAntigravityFrontmost: Bool = false
    private(set) var gitBranch: String?
    private(set) var gitDirtyCount: Int = 0
    private(set) var isCelebratingFinish: Bool = false

    var onChange: (() -> Void)?
    var onTurnFinished: ((ConversationState) -> Void)?

    private var lastGitWorkspace: String?
    private var lastCelebratedKey: String?
    private var celebrationWorkItem: DispatchWorkItem?
    private var workspaceObservers: [NSObjectProtocol] = []
    private let gitQueue = DispatchQueue(label: "com.kiki.antigravitybuddy.git", qos: .utility)

    init() {
        registerObservers()
        refreshAntigravityProcessState(notify: false)
        reloadStateFromDisk(notify: false)
    }

    deinit {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveEveryObserver(center, Unmanaged.passUnretained(self).toOpaque())
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    var primaryConversation: ConversationState? {
        let values = Array(buddyState.conversations.values)
        if let running = values
            .filter({ $0.isRunning })
            .sorted(by: { $0.updatedAt > $1.updatedAt })
            .first {
            return running
        }
        if let activeID = buddyState.activeConversationId,
           let active = buddyState.conversations[activeID] {
            return active
        }
        return values.sorted(by: { $0.updatedAt > $1.updatedAt }).first
    }

    var runningCount: Int {
        buddyState.conversations.values.filter { $0.isRunning }.count
    }

    var idleCount: Int {
        buddyState.conversations.values.filter { !$0.isRunning }.count
    }

    var activeWorkspacePath: String? {
        primaryConversation?.workspacePath ?? primaryConversation?.cwd
    }

    private func registerObservers() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observerPtr, _, _, _ in
                guard let observerPtr else { return }
                let store = Unmanaged<StateStore>.fromOpaque(observerPtr).takeUnretainedValue()
                DispatchQueue.main.async {
                    store.reloadStateFromDisk(notify: true)
                }
            },
            BuddyNotifications.stateChanged,
            nil,
            .deliverImmediately
        )

        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  Self.matchesAntigravity(app) else { return }
            self?.refreshAntigravityProcessState(notify: true)
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  Self.matchesAntigravity(app) else { return }
            self?.refreshAntigravityProcessState(notify: true)
        })

        workspaceObservers.append(wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAntigravityProcessState(notify: true)
        })
    }

    static func matchesAntigravity(_ app: NSRunningApplication) -> Bool {
        if app.bundleIdentifier == antigravityBundleID { return true }
        return app.localizedName == "Antigravity"
    }

    func refreshAntigravityProcessState(notify: Bool) {
        let running = NSWorkspace.shared.runningApplications.contains(where: Self.matchesAntigravity)
        let frontmost = NSWorkspace.shared.frontmostApplication.map(Self.matchesAntigravity) ?? false
        let changed = (running != isAntigravityRunning) || (frontmost != isAntigravityFrontmost)
        isAntigravityRunning = running
        isAntigravityFrontmost = frontmost
        if notify && changed {
            onChange?()
        }
    }

    func reloadStateFromDisk(notify: Bool) {
        let previousPrimary = primaryConversation
        if let data = try? Data(contentsOf: BuddyPaths.stateFileURL),
           var decoded = try? JSONDecoder().decode(BuddyState.self, from: data) {
            let today = DailyStats.todayKey()
            if decoded.dailyStats.dateKey != today {
                decoded.dailyStats = DailyStats.empty(dateKey: today)
            }
            buddyState = decoded
        } else {
            buddyState = .empty()
        }

        if let current = primaryConversation {
            let finishedNow = (current.status == "done" || current.status == "error")
            let wasRunning = previousPrimary?.isRunning ?? false
            let key = "\(current.id)-\(current.updatedAt)"
            if finishedNow && wasRunning && lastCelebratedKey != key {
                lastCelebratedKey = key
                startFinishWindow()
                onTurnFinished?(current)
            } else if current.isRunning {
                celebrationWorkItem?.cancel()
                isCelebratingFinish = false
            }
        }

        refreshGitStatusIfNeeded(force: previousPrimary?.isRunning == true && primaryConversation?.isRunning == false)

        if notify {
            onChange?()
        }
    }

    private func startFinishWindow() {
        celebrationWorkItem?.cancel()
        isCelebratingFinish = true
        let item = DispatchWorkItem { [weak self] in
            self?.isCelebratingFinish = false
            self?.onChange?()
        }
        celebrationWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: item)
    }

    private func refreshGitStatusIfNeeded(force: Bool) {
        guard let path = activeWorkspacePath, !path.isEmpty else {
            gitBranch = nil
            gitDirtyCount = 0
            lastGitWorkspace = nil
            return
        }
        if !force && lastGitWorkspace == path && gitBranch != nil {
            return
        }
        lastGitWorkspace = path

        gitQueue.async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = ["-C", path, "status", "--porcelain=v1", "--branch"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0,
                      let out = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async {
                        self?.gitBranch = nil
                        self?.gitDirtyCount = 0
                        self?.onChange?()
                    }
                    return
                }
                var branch: String?
                var dirty = 0
                for line in out.split(separator: "\n") {
                    if line.hasPrefix("## ") {
                        let raw = String(line.dropFirst(3))
                        branch = raw.components(separatedBy: "...").first?.trimmingCharacters(in: .whitespaces)
                        if branch == "HEAD (no branch)" { branch = "detached" }
                    } else if !line.isEmpty {
                        dirty += 1
                    }
                }
                DispatchQueue.main.async {
                    self?.gitBranch = branch
                    self?.gitDirtyCount = dirty
                    self?.onChange?()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.gitBranch = nil
                    self?.gitDirtyCount = 0
                }
            }
        }
    }

    func focusAntigravity() {
        if let app = NSWorkspace.shared.runningApplications.first(where: Self.matchesAntigravity) {
            if #available(macOS 14.0, *) {
                app.activate()
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
        } else {
            let url = URL(fileURLWithPath: "/Applications/Antigravity.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
