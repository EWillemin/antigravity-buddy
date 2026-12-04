import Cocoa
import Foundation

// Adapted from Claude Buddy Commands.swift (MIT License, Copyright (c) 2026 Janelle Tan)

struct SlashCommandItem: Equatable {
    enum SourceKind { case builtIn, workspace, personal, plugin }
    let name: String
    let source: SourceKind
}

enum AntigravityCommands {
    private static let builtInNames = [
        "plan", "compact", "goal", "schedule",
        "browser", "grill-me", "teamwork", "learn", "boost"
    ]

    static func load(workspacePath: String?) -> [SlashCommandItem] {
        var out: [SlashCommandItem] = []
        var seen = Set<String>()

        func add(_ name: String, _ source: SlashCommandItem.SourceKind) {
            let cleaned = String(name.unicodeScalars.filter {
                CharacterSet.alphanumerics.contains($0) || "-_:.".unicodeScalars.contains($0)
            })
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else { return }
            out.append(SlashCommandItem(name: cleaned, source: source))
        }

        builtInNames.forEach { add($0, .builtIn) }

        let home = FileManager.default.homeDirectoryForCurrentUser
        if let workspacePath, !workspacePath.isEmpty {
            let wsSkills = URL(fileURLWithPath: workspacePath).appendingPathComponent(".agents/skills")
            skillNames(in: wsSkills).forEach { add($0, .workspace) }
        }

        let geminiConfig = home.appendingPathComponent(".gemini/config")
        skillNames(in: geminiConfig.appendingPathComponent("skills")).forEach { add($0, .personal) }

        let pluginsDir = geminiConfig.appendingPathComponent("plugins")
        let pluginFolders = ((try? FileManager.default.contentsOfDirectory(atPath: pluginsDir.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
        for folder in pluginFolders {
            let skillsDir = pluginsDir.appendingPathComponent(folder).appendingPathComponent("skills")
            skillNames(in: skillsDir, nested: true).forEach { add($0, .plugin) }
        }

        return out
    }

    private static func skillNames(in dir: URL, nested: Bool = false) -> [String] {
        let fm = FileManager.default
        let folders = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }
        return folders.flatMap { f -> [String] in
            let sub = dir.appendingPathComponent(f)
            let skill = sub.appendingPathComponent("SKILL.md")
            guard fm.fileExists(atPath: skill.path) else {
                return nested ? skillNames(in: sub) : []
            }
            let meta = frontmatter(skill)
            if meta["user-invocable"]?.lowercased() == "false" { return [] }
            if meta["disable-slash-command"]?.lowercased() == "true" { return [] }
            return [meta["name"].flatMap { $0.isEmpty ? nil : $0 } ?? f]
        }.sorted()
    }

    private static func frontmatter(_ url: URL) -> [String: String] {
        guard let fh = FileHandle(forReadingAtPath: url.path) else { return [:] }
        defer { try? fh.close() }
        guard let s = String(data: fh.readData(ofLength: 4096), encoding: .utf8), s.hasPrefix("---") else { return [:] }
        var out: [String: String] = [:]
        for line in s.split(separator: "\n").dropFirst() {
            if line.hasPrefix("---") { break }
            guard !line.hasPrefix(" "), let i = line.firstIndex(of: ":") else { continue }
            let key = line[..<i].trimmingCharacters(in: .whitespaces)
            out[key] = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return out
    }
}

enum KeyTyper {
    static var allowed: Bool { CGPreflightPostEventAccess() }
    static func requestAccess() { _ = CGRequestPostEventAccess() }

    /// Sends a single virtual key immediately (e.g. Escape = 53, or Cmd+Shift+K) without blocking.
    static func pressKeyImmediate(_ key: CGKeyCode, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    static func type(_ text: String, pressReturn: Bool, done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let src = CGEventSource(stateID: .hidSystemState)
            func post(key: CGKeyCode, unit: UniChar?) {
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
                    e.flags = []
                    if var u = unit { e.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u) }
                    e.post(tap: .cghidEventTap)
                }
            }
            for unit in text.utf16 {
                post(key: 0, unit: unit)
                usleep(8_000)
            }
            if pressReturn {
                usleep(120_000)
                post(key: 36, unit: nil)
            }
            DispatchQueue.main.async(execute: done)
        }
    }
}

final class CommandsPage: NSView, NSScrubberDataSource, NSScrubberDelegate, NSScrubberFlowLayoutDelegate {
    private let scrubber = NSScrubber()
    private let toastBox = NSView()
    private let toastLabel = NSTextField(labelWithString: "")
    private var toastToken = 0
    private(set) var commands: [SlashCommandItem] = []
    var onPick: ((SlashCommandItem) -> Void)?
    private static let itemId = NSUserInterfaceItemIdentifier("command")

    override init(frame: NSRect) {
        super.init(frame: frame)
        scrubber.translatesAutoresizingMaskIntoConstraints = false
        scrubber.dataSource = self
        scrubber.delegate = self
        scrubber.mode = .free
        scrubber.isContinuous = false
        scrubber.selectionBackgroundStyle = .roundedBackground
        scrubber.showsAdditionalContentIndicators = true
        let layout = NSScrubberFlowLayout()
        layout.itemSpacing = 6
        scrubber.scrubberLayout = layout
        scrubber.register(CommandItemView.self, forItemIdentifier: Self.itemId)
        addSubview(scrubber)

        toastBox.translatesAutoresizingMaskIntoConstraints = false
        toastBox.wantsLayer = true
        toastBox.layer?.backgroundColor = NSColor.black.cgColor
        toastBox.isHidden = true
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.alignment = .center
        toastLabel.lineBreakMode = .byTruncatingTail
        toastBox.addSubview(toastLabel)
        addSubview(toastBox)

        NSLayoutConstraint.activate([
            scrubber.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrubber.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrubber.topAnchor.constraint(equalTo: topAnchor),
            scrubber.bottomAnchor.constraint(equalTo: bottomAnchor),
            toastBox.leadingAnchor.constraint(equalTo: leadingAnchor),
            toastBox.trailingAnchor.constraint(equalTo: trailingAnchor),
            toastBox.topAnchor.constraint(equalTo: topAnchor),
            toastBox.bottomAnchor.constraint(equalTo: bottomAnchor),
            toastLabel.leadingAnchor.constraint(equalTo: toastBox.leadingAnchor, constant: 8),
            toastLabel.trailingAnchor.constraint(equalTo: toastBox.trailingAnchor, constant: -8),
            toastLabel.centerYAnchor.constraint(equalTo: toastBox.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func setCommands(_ list: [SlashCommandItem]) {
        guard list != commands else { return }
        commands = list
        scrubber.reloadData()
        if !list.isEmpty {
            scrubber.scrollItem(at: 0, to: .leading)
        }
    }

    func toast(_ message: String, seconds: Double = 2.4) {
        toastToken += 1
        let token = toastToken
        toastLabel.stringValue = message
        toastBox.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.toastToken == token else { return }
            self.toastBox.isHidden = true
        }
    }

    func numberOfItems(for scrubber: NSScrubber) -> Int { commands.count }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        let v = scrubber.makeItem(withIdentifier: Self.itemId, owner: nil) as? CommandItemView ?? CommandItemView()
        v.command = commands[index]
        return v
    }

    func scrubber(_ scrubber: NSScrubber, layout: NSScrubberFlowLayout, sizeForItemAt index: Int) -> NSSize {
        NSSize(width: ceil(CommandItemView.width(of: commands[index])), height: 30)
    }

    func scrubber(_ scrubber: NSScrubber, didSelectItemAt index: Int) {
        guard commands.indices.contains(index) else { return }
        onPick?(commands[index])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            scrubber.selectedIndex = -1
        }
    }
}

final class CommandItemView: NSScrubberItemView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var command: SlashCommandItem? { didSet { needsDisplay = true } }
    private static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    private static let padding: CGFloat = 12

    static func width(of c: SlashCommandItem) -> CGFloat {
        NSAttributedString(string: "/" + c.name, attributes: [.font: font]).size().width + padding * 2
    }

    private static func color(_ k: SlashCommandItem.SourceKind) -> NSColor {
        switch k {
        case .builtIn: return .white
        case .workspace: return NSColor(srgbRed: 0.95, green: 0.76, blue: 0.31, alpha: 1)
        case .personal: return NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)
        case .plugin: return NSColor(srgbRed: 0.44, green: 0.72, blue: 0.91, alpha: 1)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cmd = command else { return }
        NSColor(white: 1, alpha: 0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        let s = NSMutableAttributedString(string: "/", attributes: [
            .font: Self.font,
            .foregroundColor: NSColor(white: 1, alpha: 0.45)
        ])
        s.append(NSAttributedString(string: cmd.name, attributes: [
            .font: Self.font,
            .foregroundColor: Self.color(cmd.source)
        ]))
        let sz = s.size()
        s.draw(at: NSPoint(x: bounds.minX + Self.padding, y: bounds.midY - sz.height / 2))
    }
}
