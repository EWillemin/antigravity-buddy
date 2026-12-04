import Cocoa
import QuartzCore

// Adapted from Touchbar Claude / Claude Buddy (MIT License, Copyright (c) 2026 Janelle Tan)

enum BuddyMood: String { case idle, working, waiting, done }

enum BuddyActivity: CaseIterable {
    case build, read, write, command, web, search, agent, think

    static func from(tool: String) -> BuddyActivity {
        let t = tool.lowercased()
        if t.isEmpty { return .think }
        if t.contains("command") || t.contains("workflow") { return .command }
        if t.contains("edit") || t.contains("write") { return .write }
        if t.contains("read") || t.contains("list") || t.contains("resource") { return .read }
        if t.contains("search") || t.contains("grep") || t.contains("find") { return .search }
        if t.contains("browser") || t.contains("web") { return .web }
        if t.contains("subagent") || t.contains("message") || t.contains("swarm") { return .agent }
        return .build
    }
}

enum BuddyCelebration { case normal, commit, push, tests }

struct BuddyScene {
    var mood: BuddyMood
    var t: Double
    var title: String
    var subtitle: String
    var activity: BuddyActivity = .think
    var workSecs: Double = 0
    var heavy = false
    var night = false
    var isError = false
    var celebration: BuddyCelebration = .normal
}

private struct ArmPose { var dx: CGFloat = 0; var dy: CGFloat = 0; var rot: CGFloat = 0 }
private enum EyeStyle { case normal, focused, happy, alert }

private struct Pose {
    var gx: CGFloat = 0, gy: CGFloat = 0
    var bodyDX: CGFloat = 0, bodyDY: CGFloat = 0, bodyRot: CGFloat = 0, bodySY: CGFloat = 1
    var eyeDX: CGFloat = 0, eyeDY: CGFloat = 0, blink: CGFloat = 1, eyes: EyeStyle = .normal
    var lArm = ArmPose(), rArm = ArmPose()
    var legRot: [CGFloat] = [0, 0, 0, 0]
    var legSY: [CGFloat] = [1, 1, 1, 1]
    var legLift: [CGFloat] = [0, 0, 0, 0]
    var rArmHidden = false
    var rArmReach: CGFloat = 0
    var legUpperDX: CGFloat = 0
    var legHipPivot = false
}

private enum G {
    static let body = CGRect(x: 11, y: 0, width: 85, height: 60)
    static let lArm = CGRect(x: 0, y: 22, width: 22, height: 22)
    static let rArm = CGRect(x: 85, y: 22, width: 22, height: 22)
    static let lPivot = CGPoint(x: 11, y: 33)
    static let rPivot = CGPoint(x: 96, y: 33)
    static let eyeX: [CGFloat] = [20, 76]
    static let eyeY: CGFloat = 12, eyeSize: CGFloat = 11
    static let legX: [CGFloat] = [11, 32, 64, 85]
    static let legW: CGFloat = 11, hip: CGFloat = 60, ground: CGFloat = 86
    static let bodyPivot = CGPoint(x: 53.5, y: 60)
    static let viewTop: CGFloat = -21, viewUnits: CGFloat = 110
}

private func rgb(_ v: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
        green: CGFloat((v >> 8) & 0xFF) / 255,
        blue: CGFloat(v & 0xFF) / 255,
        alpha: 1
    )
}

private enum C {
    // Antigravity cosmic blue-indigo body so it stands apart from Claude while keeping high OLED contrast.
    static let body = rgb(0x5E96F5)
    static let eye = rgb(0x131D35)
    static let wood = rgb(0x8A5A3B)
    static let steel = rgb(0xA7AFB8)
    static let steelDark = rgb(0x7D858F)
    static let brick = rgb(0xC9B8A6)
    static let brickNew = rgb(0xF0DCC4)
    static let pole = rgb(0xD9D4CB)
    static let gold = rgb(0xF2C14E)
    static let ink = rgb(0x1E1E1E)
    static let flagDark = rgb(0x4A4A4A)
    static let paper = rgb(0xF4F1EA)
    static let confetti: [CGColor] = [0x5E96F5, 0xF2C14E, 0x6FB7E8, 0x8BD17C, 0xE86FA8, 0xF4F1EA].map(rgb)
    static let blue = rgb(0x6A9BCC)
    static let blueDark = rgb(0x4F7FB0)
    static let green = rgb(0x8BD17C)
    static let greenDark = rgb(0x5FAE52)
    static let screen = rgb(0x15171A)
    static let yellow = rgb(0xF2C14E)
    static let pink = rgb(0xE8899B)
    static let lead = rgb(0x3A3A3A)
    static let sweat = rgb(0x9FD3F5)
    static let capBlue = rgb(0x3F57A8)
    static let mug = rgb(0xF4F1EA)
    static let coffee = rgb(0x6B4226)
    static let red = rgb(0xE4574F)
    static let flame = rgb(0xF59E3A)
}

private func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp01((t - a) / (b - a)) }
private func power2Out(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
private func power2InOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
private func power3In(_ x: Double) -> Double { x * x * x }
private func sineOut(_ x: Double) -> Double { sin(x * .pi / 2) }
private func power1InOut(_ x: Double) -> Double { power2InOut(x) * 0.5 + x * 0.5 }
private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func rad(_ deg: CGFloat) -> CGFloat { deg * .pi / 180 }
private func fmod(_ a: Double, _ b: Double) -> Double { let r = a.truncatingRemainder(dividingBy: b); return r < 0 ? r + b : r }

private struct LCG {
    var s: UInt64
    init(_ seed: Int) { s = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 1013904223) | 1 }
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double((s >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }
}

// MARK: - Poses

private func breathe(_ p: inout Pose, _ t: Double) {
    let b = sin(t * 2 * .pi / 2.8)
    p.bodySY = 1 + 0.02 * CGFloat(b)
    p.lArm.dy -= 0.7 * CGFloat(b)
    p.rArm.dy -= 0.7 * CGFloat(b)
}

private func blink(_ p: inout Pose, _ t: Double) {
    let bt = fmod(t, 3.7)
    if bt > 3.56 || (Int(t / 3.7) % 3 == 2 && bt > 3.30 && bt < 3.42) { p.blink = 0.15 }
}

private func lean(_ p: inout Pose, _ k: Double) {
    let a = CGFloat(abs(k)), s: CGFloat = k < 0 ? -1 : 1
    p.eyeDX += 3 * s * a
    p.bodyRot += 3 * s * a
    p.bodyDX += 3 * s * a
    p.bodyDY -= 5 * a
    let rot: [CGFloat] = k < 0 ? [-7, -8, -8, -9] : [9, 8, 8, 7]
    let sy: [CGFloat] = k < 0 ? [0.35, 0.3, 0.2, 0.15] : [0.15, 0.2, 0.3, 0.35]
    for i in 0..<4 { p.legRot[i] += rot[i] * a; p.legSY[i] += sy[i] * a }
}

private let walkDistance: CGFloat = 70
private let lookDuration = 3.4
private let walkDuration = 1.5
private let restDuration = 0.6
private let restAfterWalk = 1.8
private let idleHalf = restDuration + lookDuration + walkDuration + restAfterWalk
private let idleLoop = idleHalf * 2

private func idlePose(_ t: Double) -> Pose {
    var p = Pose()
    let lt = fmod(t, idleLoop)
    let goingBack = lt >= idleHalf
    let u = goingBack ? lt - idleHalf : lt
    let dir: CGFloat = goingBack ? -1 : 1
    let startX: CGFloat = goingBack ? walkDistance : 0
    p.gx = startX

    if u < restDuration {
        breathe(&p, u)
        blink(&p, t)
        return p
    }
    let v = u - restDuration
    if v < lookDuration {
        var k = 0.0
        if v < 1.0 { k = -power2Out(seg(v, 0, 0.35)) }
        else if v < 2.0 { k = lerp(-1, 1, power2InOut(seg(v, 1.0, 1.35))) }
        else { k = 1 - power2Out(seg(v, 2.0, 2.3)) }
        lean(&p, k)
        if v < 2.3 { blink(&p, t) }
        if v >= 2.3 { p.eyeDY = CGFloat(4 * power2Out(seg(v, 2.3, 2.45))) }
        if v >= 2.55 && v < 2.65 {
            let c = power3In(seg(v, 2.55, 2.65))
            p.bodyDY = CGFloat(8 * c); p.lArm.dy = CGFloat(4 * c); p.rArm.dy = CGFloat(4 * c)
        } else if v >= 2.65 && v < 3.15 {
            let h = v < 2.9 ? sineOut(seg(v, 2.65, 2.9)) : 1 - power3In(seg(v, 2.9, 3.15))
            p.gy = CGFloat(-14 * h)
            p.gx += dir * CGFloat(6 * seg(v, 2.65, 3.15))
        } else if v >= 3.15 {
            let c = power2Out(seg(v, 3.15, 3.4))
            p.gx += dir * 6
            p.bodyDY = CGFloat(9 * c); p.lArm.dy = CGFloat(-2 * c); p.rArm.dy = CGFloat(-2 * c)
            p.legHipPivot = true
            p.eyeDY = CGFloat(4 * (1 - c))
            p.eyeDX = 4 * dir * CGFloat(c)
        }
        return p
    }
    let w = v - lookDuration
    if w < walkDuration {
        let prog = power1InOut(seg(w, 0, walkDuration - 0.2))
        p.gx += dir * (6 + (walkDistance - 6) * CGFloat(prog))
        p.legHipPivot = true
        let phase = w / 0.26 * 2 * .pi
        let standUp = seg(w, walkDuration - 0.2, walkDuration)
        let low = 9 * (1 - power2Out(standUp))
        p.bodyDY = CGFloat(low + 1.5 * abs(sin(phase)) * (1 - standUp))
        p.eyeDX = 4 * dir
        for i in 0..<4 {
            let s = sin(phase + (i % 2 == 0 ? 0 : .pi)) * (1 - standUp)
            let up: CGFloat = s > 0.15 ? 7 : 0
            p.legLift[i] = CGFloat(low) + up
        }
        p.lArm.dy = CGFloat(-2 * (1 - standUp)); p.rArm.dy = p.lArm.dy
    } else {
        p.gx = startX + dir * walkDistance
        breathe(&p, w - walkDuration)
        blink(&p, t)
    }
    return p
}

private let hammerPeriod = 0.72
private let hammerImpact = 0.58

private func hammerAngle(_ u: Double) -> Double {
    if u < 0.34 { return lerp(95, -35, power2Out(u / 0.34)) }
    if u < 0.48 { return -35 - 5 * sin(.pi * (u - 0.34) / 0.14) }
    if u < hammerImpact { return lerp(-35, 95, power3In((u - 0.48) / 0.10)) }
    return 95 - 10 * sin(.pi * (u - hammerImpact) / (hammerPeriod - hammerImpact))
}

private func workingPose(_ t: Double) -> Pose {
    var p = Pose()
    let u = fmod(t, hammerPeriod)
    let ang = hammerAngle(u)
    p.rArm.rot = CGFloat(ang)
    p.bodyRot = CGFloat((ang - 30) / 65 * 2.5)
    p.bodyDX = CGFloat((ang - 30) / 65 * 1.5)
    if u >= hammerImpact {
        let k = 1 - (u - hammerImpact) / (hammerPeriod - hammerImpact)
        p.bodySY = 1 - 0.05 * CGFloat(k)
        p.lArm.dy = 2 * CGFloat(k)
    }
    p.eyes = .normal
    p.eyeDX = 3
    p.rArmReach = 11
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.8 }
    return p
}

private func waitingPose(_ t: Double, alert: Bool) -> Pose {
    var p = Pose()
    breathe(&p, t)
    if alert {
        p.eyes = .alert
    } else {
        blink(&p, t)
    }
    p.eyeDY = -2
    let u = fmod(t, 1.6)
    var lift = 0.0
    if u < 0.14 { lift = power2Out(u / 0.14) }
    else if u < 0.55 { lift = 1 }
    else if u < 0.68 { lift = lerp(1, -0.45, power3In(seg(u, 0.55, 0.68))) }
    else if u < 0.84 { lift = lerp(-0.45, 0.15, power2Out(seg(u, 0.68, 0.84))) }
    else if u < 0.96 { lift = lerp(0.15, 0, power2InOut(seg(u, 0.84, 0.96))) }
    p.lArm.dx = -11
    p.rArm.dx = 11
    let handsLower: CGFloat = 9
    p.lArm.dy += handsLower - CGFloat(8 * lift)
    p.rArm.dy += handsLower - CGFloat(8 * lift)
    p.bodyDY -= CGFloat(3 * max(0, lift))
    p.eyeDY -= CGFloat(1 * max(0, lift))
    return p
}

private let celebrateDuration = 3.0
private let stompFrame = 0.125

private func stompPose(_ f: Int) -> Pose {
    var p = Pose()
    p.eyes = .happy
    let m: CGFloat = f >= 4 ? -1 : 1
    switch f % 4 {
    case 0:
        p.bodyRot = -6 * m; p.bodyDX = -3 * m
        if m > 0 { p.lArm.rot = 70; p.rArm.rot = 10; p.legLift = [0, 0, 6, 6] }
        else { p.rArm.rot = -70; p.lArm.rot = -10; p.legLift = [6, 6, 0, 0] }
    case 1:
        p.gy = -11; p.bodySY = 1.04; p.lArm.rot = 78; p.rArm.rot = -78
    case 2:
        p.gy = -4; p.lArm.rot = 50; p.rArm.rot = -50
    default:
        p.bodySY = 0.92; p.lArm.rot = 20; p.rArm.rot = -20
    }
    return p
}

private let flagFrame = 0.08
private enum FlagShape { case limp, half, edge, right, left, leftHigh }
private struct FlagKey { let shape: FlagShape; let sway: CGFloat; let hand: CGFloat; let lhand: CGFloat }
private let flagRise: [FlagKey] = [
    FlagKey(shape: .limp, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .half, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: -2, hand: -1, lhand: 0),
]
private let flagLoop: [FlagKey] = [
    FlagKey(shape: .right, sway: -5, hand: -3, lhand: 4),
    FlagKey(shape: .right, sway: -5, hand: -4, lhand: 4),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 3, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 4, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 4, hand: 5, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 0, hand: 5, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
]

private func flagKey(_ tf: Double) -> FlagKey {
    let step = Int(tf / flagFrame)
    return step < flagRise.count ? flagRise[step] : flagLoop[(step - flagRise.count) % flagLoop.count]
}

private func flagPose(_ tf: Double) -> Pose {
    var p = Pose()
    let k = flagKey(tf)
    p.eyes = .happy
    p.rArmHidden = true
    p.bodyDX = k.sway
    p.legUpperDX = k.sway
    p.lArm.dx = -11
    p.lArm.dy = 10 + k.lhand
    return p
}

private func flagCells(_ shape: FlagShape) -> [(Int, Int)] {
    var cells: [(Int, Int)] = []
    func column(_ c: Int, _ top: Int, _ bottom: Int, ragged: Bool = false) {
        guard bottom >= top else { return }
        for r in top...bottom where !(ragged && (r - top) % 2 == 1) { cells.append((c, r)) }
    }
    switch shape {
    case .limp:
        column(1, 0, 4); column(2, 1, 5, ragged: true)
    case .half:
        for c in 1...5 { column(c, c / 2, c / 2 + 3, ragged: c == 5) }
    case .edge:
        column(-1, 0, 3)
        for c in 1...4 { column(c, c / 3, 5 - c / 2, ragged: c == 4) }
    case .right:
        for c in 1...7 { let top = max(0, (c - 2) / 2); column(c, top, top + 3, ragged: c == 7) }
    case .left:
        for c in 1...6 {
            let top = c <= 4 ? 0 : c - 4
            let bottom = c <= 3 ? 3 : c
            column(-c, top, bottom, ragged: c == 6)
        }
    case .leftHigh:
        for c in 1...7 {
            let top = c >= 4 ? -1 : 0
            let bottom = c <= 3 ? 4 : 3
            column(-c, top, bottom, ragged: c == 7)
        }
    }
    return cells
}

private func viewTop(_ sc: BuddyScene) -> CGFloat {
    guard sc.mood == .done else { return G.viewTop }
    let celebrateTop: CGFloat = -80
    if sc.t <= celebrateDuration { return celebrateTop }
    return CGFloat(lerp(Double(celebrateTop), -38, power2InOut(seg(sc.t - celebrateDuration, 0, 0.35))))
}

// MARK: - Activity poses

private func readPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    let u = fmod(t, 1.4)
    p.eyeDX = u < 1.15 ? CGFloat(lerp(-4, 4, u / 1.15)) : CGFloat(lerp(4, -4, power2Out(seg(u, 1.15, 1.4))))
    p.eyeDY = 4
    if fmod(t, 4.3) > 4.18 { p.blink = 0.15 }
    p.lArm.dx = 11; p.rArmHidden = true
    p.bodyRot = CGFloat(sin(t * 2 * .pi / 5.6)) * 1.2
    return p
}

private func writePose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    blink(&p, t)
    p.eyeDX = 4; p.eyeDY = 1
    p.rArmHidden = true
    p.bodyRot = 2; p.bodyDX = 2
    for i in 0..<4 { p.legRot[i] = 1.5 }
    return p
}

private func typePose(_ t: Double) -> Pose {
    var p = Pose()
    let k = t * 2 * .pi * 3.2
    p.rArm.dy = CGFloat(max(0, sin(k))) * 4
    p.lArm.dy = CGFloat(max(0, sin(k + .pi))) * 4
    p.rArmReach = 11
    p.bodyRot = 2.5; p.bodyDX = 2
    p.bodyDY = CGFloat(abs(sin(k))) * 0.8
    p.eyeDX = 4; p.eyeDY = 2
    blink(&p, t)
    for i in 0..<4 { p.legRot[i] = 2 }
    return p
}

private func globePose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    blink(&p, t)
    let u = fmod(t, 1.8)
    p.rArmReach = 11
    p.rArm.rot = u < 0.18 ? CGFloat(-40 * sineOut(u / 0.18)) : CGFloat(-40 * (1 - power2InOut(seg(u, 0.18, 0.6))))
    p.eyeDX = 4; p.eyeDY = CGFloat(-1 + sin(t * 1.7))
    return p
}

private func searchPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    let sweep = sin(t * 2 * .pi / 2.2)
    p.rArm.rot = CGFloat(18 + 26 * sweep)
    p.rArmReach = 11
    p.eyeDX = 4; p.eyeDY = CGFloat(3 + 2 * sweep)
    p.bodyRot = CGFloat(3 + 2 * sweep); p.bodyDX = 2
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.7 }
    if fmod(t, 3.1) > 3.0 { p.blink = 0.15 }
    return p
}

private func directPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    blink(&p, t)
    let u = fmod(t, 1.1)
    p.rArmReach = 11
    p.rArm.rot = CGFloat(-55 + 12 * sin(u / 1.1 * 2 * .pi))
    p.gy = u < 0.2 ? CGFloat(-3 * sin(u / 0.2 * .pi)) : 0
    p.eyeDX = 4; p.eyeDY = -1
    return p
}

private func thinkPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    p.eyeDX = 3; p.eyeDY = -3
    let look = fmod(t, 5.0)
    if look > 2.4 && look < 3.6 { p.eyeDX = -2 }
    if fmod(t, 4.1) > 3.98 { p.blink = 0.15 }
    p.bodyRot = CGFloat(sin(t * 2 * .pi / 3.4)) * 2
    return p
}

private func coffeePose(_ t: Double, sip: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    p.eyes = sip > 0.35 && sip < 0.75 ? .happy : .normal
    p.lArm.dx = 11
    p.bodyRot = CGFloat(-3 * sin(sip * .pi))
    p.eyeDX = -2
    return p
}

private func sleepPose(_ t: Double) -> Pose {
    var p = Pose()
    let b = sin(t * 2 * .pi / 4.2)
    p.legHipPivot = true
    let low: CGFloat = 10
    p.bodyDY = low + CGFloat(b) * 0.8
    p.bodySY = 1 + 0.025 * CGFloat(b)
    for i in 0..<4 { p.legLift[i] = low }
    p.blink = 0.12
    p.eyeDY = 3
    p.lArm.dy = 6; p.rArm.dy = 6
    return p
}

private func miniPose(_ t: Double) -> Pose {
    var p = Pose()
    let phase = t / 0.22 * 2 * .pi
    p.legHipPivot = true
    for i in 0..<4 { p.legLift[i] = sin(phase + (i % 2 == 0 ? 0 : .pi)) > 0.15 ? 9 : 2 }
    p.bodyDY = 2 + CGFloat(abs(sin(phase))) * 2
    p.eyeDX = 4
    return p
}

// MARK: - Renderer

enum MascotRenderer {
    static var workingTitleWidth: CGFloat = 86

    static func draw(_ c: CGContext, bounds: CGRect, scene: BuddyScene, compact: Bool) {
        let s0 = bounds.height / G.viewUnits
        let top = viewTop(scene)
        let s = bounds.height / (G.ground + 3 - top)
        let keepCentre = G.body.midX * (s0 - s)
        let x0: CGFloat = (compact ? bounds.minX + 2 + 10 * s0 : bounds.minX + 8 + 22 * s0) + keepCentre

        if !compact {
            drawText(scene, x: bounds.minX + 8 + 22 * s0 + 206 * s0 + 10, maxX: bounds.maxX - 6, bounds: bounds)
        }

        c.saveGState()
        c.clip(to: bounds)
        c.translateBy(x: x0, y: bounds.minY - top * s)
        c.scaleBy(x: s, y: s)
        drawStage(c, scene, compact: compact)
        c.restoreGState()
    }

    private static func drawStage(_ c: CGContext, _ sc: BuddyScene, compact: Bool) {
        let t = sc.t
        switch sc.mood {
        case .idle:
            if sc.night {
                drawMascot(c, sleepPose(t), bodyProp: { c in drawNightcap(c); if sc.heavy { drawSweat(c, t) } })
                drawZzz(c, t)
                return
            }
            var p = idlePose(t)
            if compact { p.gx = 0 }
            drawMascot(c, p, bodyProp: sc.heavy ? { c in drawSweat(c, t) } : nil)

        case .waiting:
            let p = waitingPose(t, alert: sc.isError)
            drawMascot(c, p, bodyProp: sc.heavy ? { c in drawSweat(c, t) } : nil)
            drawBubble(c, t, isError: sc.isError)

        case .working:
            drawWork(c, sc, compact: compact)

        case .done:
            let pal = celebrationPalette(sc.celebration)
            drawConfetti(c, t, colors: pal)
            if t < celebrateDuration {
                drawCelebrationProp(c, sc.celebration, t)
                drawStompSprite(c, Int(t / stompFrame) % 8)
            } else {
                let tf = t - celebrateDuration
                drawMascot(c, flagPose(tf), bodyProp: { c in drawFlag(c, tf) })
            }
        }
    }

    private static func applyArm(_ c: CGContext, _ a: ArmPose, pivot: CGPoint) {
        c.translateBy(x: a.dx, y: a.dy)
        c.translateBy(x: pivot.x, y: pivot.y)
        c.rotate(by: rad(a.rot))
        c.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private static func applyBody(_ c: CGContext, _ p: Pose) {
        c.translateBy(x: p.bodyDX, y: p.bodyDY)
        c.translateBy(x: G.bodyPivot.x, y: G.bodyPivot.y)
        c.rotate(by: rad(p.bodyRot))
        c.scaleBy(x: 1, y: p.bodySY)
        c.translateBy(x: -G.bodyPivot.x, y: -G.bodyPivot.y)
    }

    private static func drawMascot(_ c: CGContext, _ p: Pose, prop: ((CGContext) -> Void)? = nil,
                                   bodyProp: ((CGContext) -> Void)? = nil) {
        c.saveGState()
        c.translateBy(x: p.gx, y: p.gy)

        c.saveGState()
        c.clip(to: CGRect(x: -200, y: -200, width: 600, height: 200 + G.ground))
        let h = G.ground - G.hip
        for i in 0..<4 {
            c.saveGState()
            if p.legHipPivot {
                c.translateBy(x: p.bodyDX, y: 0)
                c.translateBy(x: G.legX[i] + G.legW / 2, y: G.hip)
                c.rotate(by: rad(p.legRot[i]))
                c.scaleBy(x: 1, y: p.legSY[i])
                c.setFillColor(C.body)
                c.fill(CGRect(x: -G.legW / 2, y: -6, width: G.legW, height: h + 6 - p.legLift[i]))
            } else {
                let dx = p.legUpperDX * (i == 0 || i == 3 ? 0.85 : 0.75)
                c.translateBy(x: G.legX[i] + G.legW / 2 + dx, y: G.ground)
                c.rotate(by: rad(p.legRot[i]))
                c.scaleBy(x: 1, y: p.legSY[i])
                c.setFillColor(C.body)
                c.fill(CGRect(x: -G.legW / 2, y: -(h + 4) + p.legLift[i], width: G.legW, height: h + 4 - p.legLift[i]))
            }
            c.restoreGState()
        }
        c.restoreGState()

        c.saveGState()
        applyBody(c, p)
        c.setFillColor(C.body)
        c.fill(G.body)

        c.saveGState()
        applyArm(c, p.lArm, pivot: G.lPivot)
        c.setFillColor(C.body)
        c.fill(G.lArm)
        c.restoreGState()

        if !p.rArmHidden {
            c.saveGState()
            applyArm(c, p.rArm, pivot: G.rPivot)
            if let prop {
                prop(c)
            } else {
                c.setFillColor(C.body)
                c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + p.rArmReach, height: G.rArm.height))
            }
            c.restoreGState()
        }

        drawEyes(c, p)
        bodyProp?(c)
        c.restoreGState()
        c.restoreGState()
    }

    private static func drawEyes(_ c: CGContext, _ p: Pose) {
        c.setFillColor(C.eye)
        for ex in G.eyeX {
            let x = ex + p.eyeDX, y = G.eyeY + p.eyeDY, s = G.eyeSize
            switch p.eyes {
            case .normal:
                let h = max(2, s * p.blink)
                c.fill(CGRect(x: x, y: y + (s - h) / 2, width: s, height: h))
            case .focused:
                c.fill(CGRect(x: x, y: y + s * 0.25, width: s, height: s * 0.5))
            case .alert:
                c.fill(CGRect(x: x + s * 0.28, y: y, width: s * 0.44, height: s * 0.62))
                c.fill(CGRect(x: x + s * 0.28, y: y + s * 0.76, width: s * 0.44, height: s * 0.26))
            case .happy:
                c.fill(CGRect(x: x, y: y + s * 0.45, width: s * 0.35, height: s * 0.3))
                c.fill(CGRect(x: x + s * 0.3, y: y + s * 0.15, width: s * 0.4, height: s * 0.3))
                c.fill(CGRect(x: x + s * 0.65, y: y + s * 0.45, width: s * 0.35, height: s * 0.3))
            }
        }
    }

    private static func drawHammer(_ c: CGContext) {
        c.setFillColor(C.wood)
        c.fill(CGRect(x: 112, y: 8, width: 6, height: 32))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 103, y: 1, width: 24, height: 11))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: 103, y: 9, width: 24, height: 3))
        c.setFillColor(C.body)
        c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + 11, height: G.rArm.height))
    }

    private static func drawFlag(_ c: CGContext, _ tf: Double) {
        let k = flagKey(tf)
        let hx = 104 + k.hand, hy: CGFloat = 29
        let bx = hx + 7, by = hy + 9
        let poleTop = by - 88, cell: CGFloat = 4.6

        c.setFillColor(C.pole)
        c.fill(CGRect(x: bx - 1.5, y: poleTop, width: 3, height: 88))
        c.setFillColor(C.gold)
        c.fill(CGRect(x: bx - 3, y: poleTop - 4, width: 6, height: 5))
        c.setFillColor(C.flagDark)
        for (col, row) in flagCells(k.shape) {
            c.fill(CGRect(x: bx + (col < 0 ? CGFloat(col) * cell - 1.5 : CGFloat(col - 1) * cell + 1.5),
                          y: poleTop + CGFloat(row) * cell, width: cell + 0.3, height: cell + 0.3))
        }
        c.setFillColor(C.body)
        c.fill(CGRect(x: 85, y: hy, width: hx + 16 - 85, height: 14))
        c.fill(CGRect(x: hx, y: hy - 3, width: 16, height: 16))
    }

    private static func drawWall(_ c: CGContext, _ t: Double) {
        let brickW: CGFloat = 20, brickH: CGFloat = 11, rows = 4
        let cycle = 8 * hammerPeriod
        let inCycle = fmod(t, cycle)
        let placed = min(7, Int(inCycle / hammerPeriod))
        let lastU = fmod(inCycle, hammerPeriod)
        let justHit = lastU >= hammerImpact && placed < 8
        let ox: CGFloat = 132

        for slot in 0...7 {
            let row = slot / 2
            let col = slot % 2
            let shift: CGFloat = row % 2 == 1 ? brickW * 0.45 : 0
            let bx = ox + CGFloat(col) * (brickW + 2) + shift
            let by = G.ground - CGFloat(row + 1) * (brickH + 1)
            let isCur = slot == placed
            if slot < placed || (isCur && justHit) {
                let fresh = isCur && justHit ? 1 - (lastU - hammerImpact) / (hammerPeriod - hammerImpact) : 0
                c.setFillColor(fresh > 0.3 ? C.brickNew : C.brick)
                c.fill(CGRect(x: bx, y: by, width: brickW, height: brickH))
                c.setFillColor(CGColor(gray: 0, alpha: 0.18))
                c.fill(CGRect(x: bx, y: by + brickH - 2, width: brickW, height: 2))
            }
            if row == rows - 1 && slot == 7 { break }
        }
    }

    private static func drawSparks(_ c: CGContext, _ t: Double) {
        let u = fmod(t, hammerPeriod)
        guard u >= hammerImpact else { return }
        let dt = (u - hammerImpact) / (hammerPeriod - hammerImpact)
        let dirs: [(CGFloat, CGFloat)] = [(1, -1.6), (1.7, -0.8), (1.3, 0.2), (-0.7, -1.4), (0.3, -2.0)]
        for (i, d) in dirs.enumerated() {
            let x = 132 + d.0 * CGFloat(dt) * 26
            let y = 52 + d.1 * CGFloat(dt) * 22 + CGFloat(dt * dt) * 14
            let a = max(0, 1 - dt * 1.2)
            c.setFillColor(i % 2 == 0 ? CGColor(srgbRed: 1, green: 0.85, blue: 0.35, alpha: CGFloat(a))
                                      : CGColor(srgbRed: 1, green: 0.55, blue: 0.2, alpha: CGFloat(a)))
            let sz: CGFloat = 5 * (1 - CGFloat(dt) * 0.4)
            c.fill(CGRect(x: x - sz / 2, y: y - sz / 2, width: sz, height: sz))
        }
    }

    private static let stompFrames: [[String]] = [
        ["......###......", "....#######....", "...#########...", "...##.###.##...", "...#########...", "...#########...", "....##...##....", "...##.....##..."],
        ["....#####......", "...#######.....", "..##.###.##....", "..#########....", "..#########....", "...##...##.....", "..##.....##....", "..............."],
        ["......#####....", ".....#######...", "....##.###.##..", "....#########..", "....#########..", ".....##...##...", "....##.....##..", "..............."],
        ["......###......", "....#######....", "...#########...", "...##.###.##...", "...#########...", "...#########...", "....##...##....", "...##.....##..."],
        ["......###......", "....#######....", "...#########...", "...##.###.##...", "...#########...", "...#########...", "....##...##....", "...##.....##..."],
        ["....#####......", "...#######.....", "..##.###.##....", "..#########....", "..#########....", "...##...##.....", "..##.....##....", "..............."],
        ["......#####....", ".....#######...", "....##.###.##..", "....#########..", "....#########..", ".....##...##...", "....##.....##..", "..............."],
        ["......###......", "....#######....", "...#########...", "...##.###.##...", "...#########...", "...#########...", "....##...##....", "...##.....##..."],
    ]

    private static func drawStompSprite(_ c: CGContext, _ frame: Int) {
        let rows = stompFrames[frame % stompFrames.count]
        let px: CGFloat = 6.2
        let ox: CGFloat = 54 - CGFloat(rows[0].count) * px / 2
        let oy: CGFloat = G.ground - CGFloat(rows.count) * px
        glyph(c, rows, x: ox, y: oy, px: px, color: C.body)
    }

    private static func celebrationPalette(_ k: BuddyCelebration) -> [CGColor] {
        switch k {
        case .normal: return [C.body, rgb(0xF2C14E), rgb(0x6FB7E8)]
        case .commit: return [rgb(0xF2C14E), C.body, rgb(0xF4F1EA)]
        case .push:   return [rgb(0x6A9BCC), rgb(0xF59E3A), rgb(0xF4F1EA)]
        case .tests:  return [rgb(0x8BD17C), rgb(0x5FAE52), rgb(0xF4F1EA)]
        }
    }

    private static func drawConfetti(_ c: CGContext, _ t: Double, colors: [CGColor]) {
        for i in 0..<24 {
            var r = LCG(i * 19 + 3)
            let startX = CGFloat(-10 + 185 * r.next())
            let speed = 35 + 45 * r.next()
            let period = 3.2 + 1.5 * r.next()
            let u = fmod(t + r.next() * period, period)
            let y = -80 + CGFloat(u * speed)
            guard y < G.ground + 6 else { continue }
            let x = startX + CGFloat(sin(u * 4 + Double(i))) * 8
            c.setFillColor(colors[i % colors.count])
            c.fill(CGRect(x: x, y: y, width: 5, height: 4))
        }
    }

    private static func drawBubble(_ c: CGContext, _ t: Double, isError: Bool) {
        let bx: CGFloat = 114, by: CGFloat = -16, bw: CGFloat = 24, bh: CGFloat = 24
        let pulse = 1 + 0.08 * sin(t * 2 * .pi / 0.9)
        c.saveGState()
        c.translateBy(x: bx + bw / 2, y: by + bh / 2)
        c.scaleBy(x: CGFloat(pulse), y: CGFloat(pulse))
        c.translateBy(x: -bw / 2, y: -bh / 2)
        c.setFillColor(isError ? C.red : C.gold)
        c.fill(CGRect(x: 0, y: 0, width: bw, height: bh))
        c.fill(CGRect(x: -3, y: bh - 6, width: 5, height: 5))
        c.setFillColor(C.ink)
        c.fill(CGRect(x: bw / 2 - 2.2, y: 4, width: 4.4, height: 10))
        c.fill(CGRect(x: bw / 2 - 2.2, y: 16.5, width: 4.4, height: 4))
        c.restoreGState()
    }

    private static func drawText(_ sc: BuddyScene, x: CGFloat, maxX: CGFloat, bounds: CGRect) {
        let titleColor: NSColor = sc.isError ? NSColor(srgbRed: 1, green: 0.45, blue: 0.42, alpha: 1) : .white
        let title = NSAttributedString(string: sc.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
            .foregroundColor: titleColor,
        ])
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let sub = NSAttributedString(string: sc.subtitle, attributes: [
            .paragraphStyle: para,
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor(white: 1, alpha: 0.65),
        ])
        let th = title.size().height
        let y = bounds.midY - th / 2
        title.draw(at: NSPoint(x: x, y: y))
        let titleCol = sc.mood == .working ? workingTitleWidth : title.size().width
        let subX = x + titleCol + 10
        sub.draw(
            with: NSRect(x: subX, y: y + (th - sub.size().height) / 2 + 0.5, width: max(0, maxX - subX), height: sub.size().height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }

    private static func glyph(_ c: CGContext, _ rows: [String], x: CGFloat, y: CGFloat, px: CGFloat, color: CGColor) {
        var rects: [CGRect] = []
        for (r, row) in rows.enumerated() {
            for (col, ch) in row.enumerated() where ch == "#" {
                rects.append(CGRect(x: x + CGFloat(col) * px, y: y + CGFloat(r) * px, width: px + 0.2, height: px + 0.2))
            }
        }
        c.setFillColor(color)
        c.beginPath(); c.addRects(rects); c.fillPath()
    }

    private static func drawWork(_ c: CGContext, _ sc: BuddyScene, compact: Bool) {
        let tired = sc.workSecs > 30 * 60
        let t = tired ? sc.t * 0.8 : sc.t
        if sc.workSecs > 10 * 60 {
            let u = fmod(sc.t, 22)
            if u > 17.5 {
                let sip = (u - 17.5) / 4.5
                var p = coffeePose(sc.t, sip: sip)
                if tired { p.blink = min(p.blink, 0.5) }
                drawMascot(c, p, bodyProp: { c in drawMug(c, sip, sc.t); if sc.heavy { drawSweat(c, sc.t) } })
                return
            }
        }
        let sweat: ((CGContext) -> Void)? = sc.heavy ? { c in drawSweat(c, t) } : nil
        func tiredEyes(_ p: inout Pose) {
            guard tired else { return }
            if p.eyes == .normal { p.blink = min(p.blink, 0.45) }
            p.bodyDY += 2
        }
        switch sc.activity {
        case .build:
            if !compact { drawWall(c, t) }
            var p = workingPose(t); tiredEyes(&p)
            drawMascot(c, p, prop: drawHammer, bodyProp: sweat)
            drawSparks(c, t)
        case .read:
            var p = readPose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: { c in drawBook(c, t); sweat?(c) })
        case .write:
            if !compact { drawEasel(c, t) }
            var p = writePose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: sweat)
            drawPencilArm(c, t, p)
        case .command:
            if !compact { drawLaptop(c, t) }
            var p = typePose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: sweat)
        case .web:
            if !compact { drawGlobe(c, t) }
            var p = globePose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: sweat)
        case .search:
            if !compact { drawCodeGround(c, t) }
            var p = searchPose(t); tiredEyes(&p)
            drawMascot(c, p, prop: drawMagnifier, bodyProp: sweat)
        case .agent:
            if !compact { drawMinis(c, t) }
            var p = directPose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: sweat)
        case .think:
            var p = thinkPose(t); tiredEyes(&p)
            drawMascot(c, p, bodyProp: sweat)
            drawThought(c, t)
        }
    }

    private static func drawBook(_ c: CGContext, _ t: Double) {
        let top: CGFloat = 31, bottom: CGFloat = 55
        c.setFillColor(C.blueDark)
        c.fill(CGRect(x: 20, y: top - 1, width: 68, height: bottom - top + 3))
        c.setFillColor(C.paper)
        c.fill(CGRect(x: 23, y: top, width: 30, height: bottom - top))
        c.fill(CGRect(x: 55, y: top, width: 30, height: bottom - top))
        c.setFillColor(CGColor(gray: 0.55, alpha: 1))
        c.fill(CGRect(x: 53, y: top, width: 2, height: bottom - top))
        let read = fmod(t, 1.4 * 5) / 1.4
        c.setFillColor(CGColor(gray: 0.62, alpha: 1))
        let widths: [CGFloat] = [22, 18, 24, 15, 20]
        for i in 0..<5 {
            let y = top + 4 + CGFloat(i) * 4
            c.fill(CGRect(x: 26, y: y, width: widths[(i + 2) % 5], height: 1.6))
            let shade: CGFloat = Double(i) < read ? 0.38 : 0.62
            c.setFillColor(CGColor(gray: shade, alpha: 1))
            c.fill(CGRect(x: 58, y: y, width: widths[i], height: 1.6))
            c.setFillColor(CGColor(gray: 0.62, alpha: 1))
        }
        c.setFillColor(C.body)
        c.fill(CGRect(x: 10, y: 38, width: 14, height: 14))
        c.fill(CGRect(x: 84, y: 38, width: 14, height: 14))
    }

    private static let easel = (x: CGFloat(124), y: CGFloat(14), w: CGFloat(50), h: CGFloat(44))
    private static let lineCount = 5, lineTime = 1.15

    private static func pencilTip(_ t: Double) -> (CGPoint, Int, Double) {
        let cycle = Double(lineCount) * lineTime + 0.8
        let u = fmod(t, cycle)
        let line = min(lineCount - 1, Int(u / lineTime))
        let prog = u >= Double(lineCount) * lineTime ? 1 : fmod(u, lineTime) / lineTime
        let x = easel.x + 8 + CGFloat(prog) * (easel.w - 16)
        let y = easel.y + 9 + CGFloat(line) * 7 + CGFloat(sin(t * 38)) * 1.2
        return (CGPoint(x: x, y: y), line, prog)
    }

    private static func drawEasel(_ c: CGContext, _ t: Double) {
        let e = easel
        c.setFillColor(C.wood)
        c.fill(CGRect(x: e.x + 6, y: e.y + e.h, width: 4, height: G.ground - e.y - e.h))
        c.fill(CGRect(x: e.x + e.w - 10, y: e.y + e.h, width: 4, height: G.ground - e.y - e.h))
        c.fill(CGRect(x: e.x - 2, y: e.y - 2, width: e.w + 4, height: e.h + 4))
        let cycle = Double(lineCount) * lineTime + 0.8
        let u = fmod(t, cycle)
        let slide = u > Double(lineCount) * lineTime + 0.3 ? power2InOut(seg(u, Double(lineCount) * lineTime + 0.3, cycle)) : 0
        c.saveGState()
        c.clip(to: CGRect(x: e.x, y: e.y, width: e.w, height: e.h))
        c.setFillColor(C.paper)
        c.fill(CGRect(x: e.x, y: e.y, width: e.w, height: e.h))
        c.translateBy(x: 0, y: CGFloat(slide) * e.h)
        let (_, line, prog) = pencilTip(t)
        c.setFillColor(C.lead)
        for i in 0..<lineCount {
            let full = i < line || (u >= Double(lineCount) * lineTime)
            let w = (e.w - 16) * (full ? 1 : (i == line ? CGFloat(prog) : 0))
            guard w > 0 else { continue }
            var x: CGFloat = 0
            var k = LCG(i * 7 + 3)
            while x < w {
                let dash = CGFloat(4 + 6 * k.next())
                c.fill(CGRect(x: e.x + 8 + x, y: e.y + 8 + CGFloat(i) * 7, width: min(dash, w - x), height: 1.8))
                x += dash + 2.5
            }
        }
        c.restoreGState()
        c.setFillColor(C.gold)
        c.fill(CGRect(x: e.x + e.w / 2 - 7, y: e.y - 5, width: 14, height: 6))
    }

    private static func drawPencilArm(_ c: CGContext, _ t: Double, _ p: Pose) {
        let (tip, _, _) = pencilTip(t)
        let handX = tip.x - 21, handY = tip.y - 6
        c.saveGState()
        c.translateBy(x: p.gx + p.bodyDX, y: p.gy + p.bodyDY)
        c.setFillColor(C.body)
        let armY = min(max(handY, 18), 44)
        c.fill(CGRect(x: 90, y: armY + 1, width: handX - 88, height: 10))
        c.fill(CGRect(x: handX, y: handY, width: 12, height: 12))
        c.restoreGState()
        c.setFillColor(C.pink); c.fill(CGRect(x: tip.x - 25, y: tip.y - 3, width: 4, height: 5))
        c.setFillColor(C.yellow); c.fill(CGRect(x: tip.x - 21, y: tip.y - 3, width: 14, height: 5))
        c.setFillColor(rgb(0xE9C9A0)); c.fill(CGRect(x: tip.x - 7, y: tip.y - 2.5, width: 4, height: 4))
        c.setFillColor(C.lead); c.fill(CGRect(x: tip.x - 3, y: tip.y - 1.5, width: 3, height: 2.5))
    }

    private static func drawLaptop(_ c: CGContext, _ t: Double) {
        let sx: CGFloat = 124, sy: CGFloat = 40, sw: CGFloat = 56, sh: CGFloat = 38
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: sx - 3, y: sy - 3, width: sw + 6, height: sh + 6))
        c.setFillColor(C.screen)
        c.fill(CGRect(x: sx, y: sy, width: sw, height: sh))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: sx - 10, y: G.ground - 5, width: sw + 20, height: 5))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: sx - 3, y: sy + sh + 3, width: sw + 6, height: G.ground - 5 - sy - sh - 3))
        let step = 0.42
        let n = Int(t / step)
        let partial = fmod(t, step) / step
        let rows = 6
        c.saveGState()
        c.clip(to: CGRect(x: sx, y: sy, width: sw, height: sh))
        let first = max(0, n - rows + 1)
        for line in first...n {
            let row = line - first
            let y = sy + 4 + CGFloat(row) * 5.6
            var r = LCG(line * 31 + 7)
            let full = CGFloat(12 + (sw - 20) * r.next())
            let w = line == n ? full * CGFloat(min(1, partial * 1.6)) : full
            let isPrompt = line % 4 == 0
            if isPrompt { c.setFillColor(C.body); c.fill(CGRect(x: sx + 3, y: y, width: 3, height: 2.6)) }
            c.setFillColor(isPrompt ? C.paper : (r.next() > 0.8 ? C.gold : C.green))
            c.fill(CGRect(x: sx + (isPrompt ? 8 : 3), y: y, width: w, height: 2.6))
            if line == n, fmod(t, 0.5) < 0.3 {
                c.setFillColor(C.paper)
                c.fill(CGRect(x: sx + (isPrompt ? 9 : 4) + w, y: y - 0.4, width: 3, height: 3.4))
            }
        }
        c.restoreGState()
    }

    private static func drawGlobe(_ c: CGContext, _ t: Double) {
        let cx: CGFloat = 152, cy: CGFloat = 46, r: CGFloat = 22, px: CGFloat = 3.5
        c.setFillColor(C.wood)
        c.fill(CGRect(x: cx - 12, y: G.ground - 4, width: 24, height: 4))
        c.fill(CGRect(x: cx - 2, y: cy + r, width: 4, height: G.ground - 4 - cy - r))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: cx + r + 1, y: cy - 6, width: 3, height: 12))
        let u = fmod(t, 1.8)
        let spin = Double(Int(t / 1.8)) * 1.6 + 1.6 * power2Out(min(1, u / 1.2))
        var y = -r
        while y < r {
            var x = -r
            while x < r {
                let dx = x + px / 2, dy = y + px / 2
                if dx * dx + dy * dy <= r * r {
                    let lat = asin(Double(dy / r))
                    let lon = asin(max(-1, min(1, Double(dx) / (Double(r) * max(0.2, cos(lat)))))) + spin
                    let land = sin(lon * 2.0) + cos(lat * 3.2 + lon) * 0.9 + sin(lon * 5 + lat * 2) * 0.35 > 0.75
                    let edge = (dx * dx + dy * dy) > (r - 4) * (r - 4) && dx > 0
                    c.setFillColor(land ? (edge ? C.greenDark : C.green) : (edge ? C.blueDark : C.blue))
                    c.fill(CGRect(x: cx + x, y: cy + y, width: px + 0.2, height: px + 0.2))
                }
                x += px
            }
            y += px
        }
    }

    private static func drawMagnifier(_ c: CGContext) {
        c.setFillColor(C.wood)
        c.fill(CGRect(x: 112, y: 30, width: 14, height: 5))
        c.setFillColor(CGColor(srgbRed: 0.78, green: 0.9, blue: 1, alpha: 0.6))
        c.fill(CGRect(x: 129, y: 22, width: 16, height: 20))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 126, y: 19, width: 22, height: 3))
        c.fill(CGRect(x: 126, y: 42, width: 22, height: 3))
        c.fill(CGRect(x: 126, y: 22, width: 3, height: 20))
        c.fill(CGRect(x: 145, y: 22, width: 3, height: 20))
        c.setFillColor(C.body)
        c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + 11, height: G.rArm.height))
    }

    private static func drawCodeGround(_ c: CGContext, _ t: Double) {
        let sweep = (sin(t * 2 * .pi / 2.2) + 1) / 2
        let lensX = 128 + CGFloat(sweep) * 52
        var x: CGFloat = 118
        var k = LCG(11)
        while x < 205 {
            let w = CGFloat(5 + 9 * k.next())
            let hit = abs(x + w / 2 - lensX) < 9
            c.setFillColor(hit ? C.gold : CGColor(gray: 0.45, alpha: 1))
            c.fill(CGRect(x: x, y: G.ground - 4, width: w, height: 3))
            if k.next() > 0.5 {
                c.setFillColor(hit ? C.paper : CGColor(gray: 0.32, alpha: 1))
                c.fill(CGRect(x: x + 2, y: G.ground - 9, width: w * 0.7, height: 3))
            }
            x += w + 3
        }
    }

    private static func drawMinis(_ c: CGContext, _ t: Double) {
        let period = 3.3, gap = 1.1
        for i in 0..<3 {
            let lt = t - Double(i) * gap
            guard lt >= 0 else { continue }
            let u = fmod(lt, period) / period
            let x = 112 + CGFloat(u) * 120
            c.saveGState()
            let s: CGFloat = 0.34
            c.translateBy(x: x, y: G.ground * (1 - s))
            c.scaleBy(x: s, y: s)
            var p = miniPose(lt)
            p.gy = u < 0.08 ? CGFloat(-20 * sin(u / 0.08 * .pi)) : 0
            drawMascot(c, p)
            c.restoreGState()
        }
    }

    private static func drawThought(_ c: CGContext, _ t: Double) {
        let u = fmod(t, 3.0)
        let dots: [(CGFloat, CGFloat, CGFloat, Double)] = [(100, 0, 3, 0.0), (106, -7, 4.5, 0.25), (114, -15, 6, 0.5)]
        c.setFillColor(C.paper)
        for (x, y, sz, at) in dots where u >= at { c.fill(CGRect(x: x, y: y, width: sz, height: sz)) }
        guard u >= 0.75 else { return }
        let bx: CGFloat = 122, by: CGFloat = -19
        c.fill(CGRect(x: bx, y: by + 3, width: 36, height: 12))
        c.fill(CGRect(x: bx + 4, y: by, width: 28, height: 18))
        c.setFillColor(C.eye)
        for i in 0..<3 {
            let ph = t * 2 * .pi / 0.9 - Double(i) * 0.9
            let hop = CGFloat(max(0, sin(ph))) * 2.5
            c.fill(CGRect(x: bx + 8 + CGFloat(i) * 8, y: by + 7 - hop, width: 4, height: 4))
        }
    }

    private static func drawMug(_ c: CGContext, _ sip: Double, _ t: Double) {
        let up = sip < 0.25 ? power2Out(sip / 0.25) : (sip > 0.8 ? 1 - power2InOut((sip - 0.8) / 0.2) : 1)
        let mx: CGFloat = 4, my: CGFloat = 40 - CGFloat(up) * 16
        c.saveGState()
        c.translateBy(x: mx + 8, y: my + 8)
        c.rotate(by: rad(CGFloat(-25 * (sip > 0.3 && sip < 0.75 ? 1 : 0)) * CGFloat(up)))
        c.translateBy(x: -8, y: -8)
        c.setFillColor(C.mug); c.fill(CGRect(x: -2, y: -2, width: 18, height: 19))
        c.fill(CGRect(x: -8, y: 2, width: 6, height: 3)); c.fill(CGRect(x: -8, y: 10, width: 6, height: 3)); c.fill(CGRect(x: -8, y: 2, width: 3, height: 11))
        c.setFillColor(C.coffee); c.fill(CGRect(x: 0, y: -0.5, width: 14, height: 3.5))
        c.setFillColor(C.body); c.fill(CGRect(x: 10, y: 5, width: 14, height: 14))
        c.restoreGState()
        c.setFillColor(CGColor(gray: 1, alpha: 0.55))
        for i in 0..<3 {
            let st = fmod(t * 1.3 + Double(i) * 0.33, 1)
            let sxx = mx + 3 + CGFloat(i) * 4 + CGFloat(sin(st * 6 + Double(i))) * 2
            c.fill(CGRect(x: sxx, y: my - 4 - CGFloat(st) * 14, width: 2.5, height: 2.5))
        }
    }

    private static func drawSweat(_ c: CGContext, _ t: Double) {
        for (i, x) in [CGFloat(6), 99].enumerated() {
            let u = fmod(t + Double(i) * 0.7, 1.4) / 1.4
            let y = 4 + CGFloat(u * u) * 26
            let a = u < 0.75 ? 1.0 : 1 - (u - 0.75) / 0.25
            c.setFillColor(C.sweat.copy(alpha: CGFloat(a)) ?? C.sweat)
            c.fill(CGRect(x: x, y: y, width: 4, height: 4))
            c.fill(CGRect(x: x - 1.5, y: y + 4, width: 7, height: 5))
        }
    }

    private static func drawNightcap(_ c: CGContext) {
        c.setFillColor(C.capBlue)
        c.fill(CGRect(x: 58, y: -7, width: 40, height: 7))
        c.fill(CGRect(x: 64, y: -13, width: 30, height: 6))
        c.fill(CGRect(x: 72, y: -18, width: 20, height: 5))
        c.fill(CGRect(x: 86, y: -21, width: 14, height: 4))
        c.fill(CGRect(x: 96, y: -18, width: 6, height: 8))
        c.setFillColor(C.paper)
        c.fill(CGRect(x: 55, y: -3, width: 46, height: 5))
        c.fill(CGRect(x: 99, y: -12, width: 8, height: 8))
    }

    private static let zGlyph = ["####", "..#.", ".#..", "####"]
    private static func drawZzz(_ c: CGContext, _ t: Double) {
        for i in 0..<3 {
            let u = fmod(t / 3.6 + Double(i) / 3, 1)
            let px: CGFloat = 1.6 + CGFloat(u) * 1.6
            let x = 108 + CGFloat(u) * 34 + CGFloat(sin(u * 9)) * 3
            let y = 6 - CGFloat(u) * 30
            let a = u < 0.15 ? u / 0.15 : (u > 0.7 ? (1 - u) / 0.3 : 1)
            glyph(c, zGlyph, x: x, y: y, px: px, color: C.paper.copy(alpha: CGFloat(a)) ?? C.paper)
        }
    }

    private static let starGlyph = ["...#...", "..###..", "#######", ".#####.", "..###..", ".##.##.", "##...##"]
    private static let checkGlyph = ["......##", ".....##.", "##..##..", ".####...", "..##...."]
    private static let rocketGlyph = ["..#..", ".###.", ".#.#.", ".###.", ".###.", "#####", "#.#.#"]

    private static func drawCelebrationProp(_ c: CGContext, _ k: BuddyCelebration, _ t: Double) {
        switch k {
        case .normal: return
        case .commit, .tests:
            let pop = t < 0.35 ? sineOut(t / 0.35) * 1.2 : 1.2 - 0.2 * power2Out(seg(t, 0.35, 0.6))
            let px = CGFloat(5.2 * pop)
            let rows = k == .commit ? starGlyph : checkGlyph
            let w = CGFloat(rows[0].count) * px, h = CGFloat(rows.count) * px
            let bob = CGFloat(sin(t * 5)) * 2
            glyph(c, rows, x: 128 - w / 2, y: -50 - h / 2 + bob, px: px, color: k == .commit ? C.gold : C.green)
        case .push:
            let u = seg(t, 0.15, 2.6)
            let x: CGFloat = 132, y = 70 - CGFloat(power3In(u)) * 170
            let px: CGFloat = 6
            glyph(c, rocketGlyph, x: x, y: y, px: px, color: C.paper)
            c.setFillColor(C.blue)
            c.fill(CGRect(x: x + 2 * px, y: y + 2 * px, width: px, height: px))
            let flick = fmod(t, 0.12) < 0.06
            c.setFillColor(C.flame)
            c.fill(CGRect(x: x + px, y: y + 7 * px, width: 3 * px, height: flick ? 2 * px : 1.3 * px))
            c.setFillColor(C.gold)
            c.fill(CGRect(x: x + 2 * px, y: y + 7 * px, width: px, height: flick ? 3 * px : 2 * px))
        }
    }
}
