import Cocoa

// Adapted from Claude Buddy Details.swift & Stats.swift (MIT License, Copyright (c) 2026 Janelle Tan)

struct ChipRow {
    let c: CGContext
    let bounds: CGRect
    var x: CGFloat
    private var first = true
    static let labelFont = NSFont.systemFont(ofSize: 9, weight: .semibold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

    init(_ c: CGContext, bounds: CGRect, x: CGFloat) {
        self.c = c
        self.bounds = bounds
        self.x = x
    }

    mutating func chip(_ label: String, _ value: String, gauge pct: Double? = nil, gaugeWidth: CGFloat = 32,
                       joined: Bool = false, dim: Bool = false, maxWidth: CGFloat = .greatestFiniteMagnitude) {
        let room = min(maxWidth, bounds.maxX - 4 - x - (first ? 0 : joined ? 14 : 17))
        guard room > (pct == nil ? max(24, min(Self.width(value, Self.valueFont), 60)) : gaugeWidth + 6 + Self.width(value, Self.valueFont)),
              room >= Self.width(label, Self.labelFont) else { return }
        if joined && !first {
            x += 14
        } else if !first {
            c.setFillColor(CGColor(gray: 1, alpha: 0.15))
            c.fill(CGRect(x: x + 8, y: bounds.minY + 5, width: 1, height: bounds.height - 10))
            x += 17
        }
        first = false
        let vx = x + (pct == nil ? 0 : gaugeWidth + 6)
        Self.text(label, Self.labelFont, NSColor(white: 1, alpha: 0.45), at: NSPoint(x: x, y: bounds.minY + 1), maxWidth: room)
        if let pct { Self.gauge(c, x: x, y: bounds.minY + 18, pct: pct, width: gaugeWidth) }
        Self.text(value, Self.valueFont, NSColor(white: 1, alpha: dim ? 0.55 : 1),
                  at: NSPoint(x: vx, y: bounds.minY + 13), maxWidth: room - (vx - x))
        x += min(room, ceil(max(Self.width(label, Self.labelFont), vx - x + Self.width(value, Self.valueFont))))
    }

    static func width(_ s: String, _ f: NSFont) -> CGFloat {
        NSAttributedString(string: s, attributes: [.font: f]).size().width
    }

    static func gauge(_ c: CGContext, x: CGFloat, y: CGFloat, pct: Double, width w: CGFloat = 32) {
        let h: CGFloat = 6
        c.setFillColor(CGColor(gray: 1, alpha: 0.18))
        c.fill(CGRect(x: x, y: y, width: w, height: h))
        let p = min(1, max(0, pct))
        let color: CGColor = p < 0.6 ? CGColor(srgbRed: 0.55, green: 0.82, blue: 0.49, alpha: 1)
            : p < 0.85 ? CGColor(srgbRed: 0.95, green: 0.76, blue: 0.31, alpha: 1)
            : CGColor(srgbRed: 0.91, green: 0.40, blue: 0.36, alpha: 1)
        c.setFillColor(color)
        c.fill(CGRect(x: x, y: y, width: max(1, w * CGFloat(p)), height: h))
    }

    static func text(_ s: String, _ f: NSFont, _ col: NSColor, at p: NSPoint, maxWidth: CGFloat = .greatestFiniteMagnitude) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: col, .paragraphStyle: para])
        if maxWidth < .greatestFiniteMagnitude {
            a.draw(with: NSRect(x: p.x, y: p.y, width: maxWidth, height: f.pointSize + 5),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        } else {
            a.draw(at: p)
        }
    }
}

enum DetailsRenderer {
    static func compactTokens(_ n: Int) -> String {
        if n >= 1_000_000 {
            return String(format: n % 1_000_000 == 0 ? "%.0fM" : "%.1fM", Double(n) / 1_000_000)
        }
        if n >= 1000 {
            return "\(Int((Double(n) / 1000).rounded()))k"
        }
        return "\(n)"
    }

    static func contextLimit(for model: String?) -> Int {
        let lower = (model ?? "").lowercased()
        if lower.contains("claude") { return 200_000 }
        return 1_000_000
    }

    static func draw(_ c: CGContext, bounds: CGRect, store: StateStore) {
        var row = ChipRow(c, bounds: bounds, x: bounds.minX + 54)
        let conv = store.primaryConversation
        guard let conv else {
            ChipRow.text("Aucun tour enregistré pour cette session", NSFont.systemFont(ofSize: 12),
                         NSColor(white: 1, alpha: 0.65), at: NSPoint(x: bounds.minX + 54, y: bounds.midY - 8))
            return
        }

        if let model = conv.modelName, !model.isEmpty {
            row.chip("MODÈLE", prettyModel(model), maxWidth: 96)
        }
        if conv.contextTokens > 0 {
            let limit = contextLimit(for: conv.modelName)
            let pct = Double(conv.contextTokens) / Double(limit)
            row.chip("CONTEXTE", "\(compactTokens(conv.contextTokens))/\(compactTokens(limit))", gauge: pct)
        }
        if conv.stepCount > 0 {
            row.chip("ÉTAPE", "#\(conv.stepCount)", joined: false)
        }
        if let project = conv.projectName {
            var val = project
            if let branch = store.gitBranch {
                let dirty = store.gitDirtyCount > 0 ? " •\(store.gitDirtyCount)" : ""
                val += " (\(branch)\(dirty))"
            }
            row.chip("PROJET", val)
        }
    }

    static func prettyModel(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("hydrogen") { return "Hydrogen" }
        if lower.contains("flash") { return "Flash" }
        if lower.contains("pro") { return "Pro" }
        if raw.count > 14 { return String(raw.prefix(13)) + "…" }
        return raw
    }
}

final class StatsView: NSView {
    private let store: StateStore
    private let sceneProvider: () -> BuddyScene

    init(store: StateStore, sceneProvider: @escaping () -> BuddyScene) {
        self.store = store
        self.sceneProvider = sceneProvider
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        MascotRenderer.draw(c, bounds: NSRect(x: 0, y: 0, width: 46, height: bounds.height), scene: sceneProvider(), compact: true)

        var row = ChipRow(c, bounds: bounds, x: bounds.minX + 54)
        let conv = store.primaryConversation
        let stats = store.buddyState.dailyStats

        if let conv, conv.contextTokens > 0 {
            let limit = DetailsRenderer.contextLimit(for: conv.modelName)
            let pct = Double(conv.contextTokens) / Double(limit)
            row.chip("CONTEXTE", "\(DetailsRenderer.compactTokens(conv.contextTokens))/\(DetailsRenderer.compactTokens(limit))", gauge: pct)
        } else {
            row.chip("CONTEXTE", "—", dim: true)
        }

        row.chip("TOKENS", DetailsRenderer.compactTokens(stats.dailyTokens), joined: false, dim: stats.dailyTokens == 0)

        let active = store.runningCount
        if active > 0 {
            row.chip("ACTIFS", "⚡\(active)", joined: true)
        }

        row.chip("TOURS", "\(stats.completedTurns)", joined: true)
        row.chip("OUTILS", "\(stats.toolCalls)", joined: true)
        row.chip("TEMPS", formatDuration(stats.activeSeconds), joined: true)

        if stats.errorsCount > 0 {
            row.chip("ERR", "\(stats.errorsCount)", joined: true)
        }
    }

    private func formatDuration(_ secs: Double) -> String {
        let s = Int(max(0, secs))
        if s < 60 { return "\(s)s" }
        let m = s / 60
        if m < 60 { return "\(m)m\(String(format: "%02d", s % 60))" }
        return "\(m / 60)h\(String(format: "%02d", m % 60))"
    }
}
