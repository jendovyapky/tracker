import CoreMotion
import SwiftUI

/* Voda přes celou obrazovku: hladina z pružin, náklon podle gyroskopu (drží vodorovně), bublinky a robotí oči nad ní. */
final class WaterSim {
    static let shared = WaterSim()
    // hladina
    private var h = [Double](repeating: 0, count: 48), v = [Double](repeating: 0, count: 48)
    private(set) var level = 0.0
    private var vel = 0.0, slope = 0.0, slopeV = 0.0, angle = 0.0, last: Double?
    private struct Bubble { var x, y, r, s: Double }
    private var bubbles: [Bubble] = []
    // oči
    private var lx = 0.0, ly = 0.0, tx = 0.0, ty = 0.0, nextLook = 0.0, nextBlink = 1.5, blinkAt = -10.0, twice = false
    private var joy = 0.0, sad = 0.0, wide = 0.0, sleepy = 0.0, joyUntil = 0.0, wideUntil = 0.0, hop = 0.0, hopV = 0.0
    var bubbleTop = 0.0
    private var clock: Double { Date().timeIntervalSinceReferenceDate }

    // MARK: senzor
    private let motion = CMMotionManager()
    func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive, !UIAccessibility.isReduceMotionEnabled else { return }
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            // telefon naležato nemá „dole“ → náklon plynule slábne
            let g = m.gravity, flat = min(1, hypot(g.x, g.y) / 0.45)
            self.angle = max(-0.62, min(0.62, atan2(g.x, -g.y))) * flat
            let a = m.userAcceleration.x
            if abs(a) > 0.12 { for i in self.v.indices { self.v[i] += a * 26 * (Double(i) / 47 - 0.5) } }
        }
    }
    func stopMotion() { motion.stopDeviceMotionUpdates(); angle = 0 }
    func fakeTilt(_ a: Double) { angle = a; slope = tan(a) }

    // MARK: reakce
    func splash(_ power: Double, at fx: Double = 0.5) {
        let c = Int(fx * 47)
        for i in -5...5 where v.indices.contains(c + i) { v[c + i] += power * (1 - abs(Double(i)) / 6) }
        for _ in 0..<Int(power / 9) { bubbles.append(Bubble(x: fx + .random(in: -0.2...0.2), y: 0, r: .random(in: 1.5...5), s: .random(in: 90...190))) }
    }
    func drank() { wideUntil = clock + 0.25; joyUntil = clock + 1.9; hopV = -240; splash(170) }
    func poke(_ fx: Double) { splash(80, at: fx); joyUntil = clock + 0.9; hopV = -150 }
    func look(_ x: Double, _ y: Double) { tx = max(-9, min(9, x)); ty = max(-4, min(4, y)); nextLook = clock + 1.4 }
    func settle(_ l: Double) { level = l; vel = 0 } // screenshoty

    // MARK: snímek
    struct Look { var ml: Int, goal: Int, pace: Int, floor: CGFloat, top: CGFloat, pour: Int, thirsty: Bool, night: Bool, done: Bool }

    func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ k: Look) {
        let now = clock, dt = min(0.033, max(0.001, now - (last ?? now))); last = now
        let W = Double(size.width), floor = Double(k.floor), H = floor - Double(k.top)
        let goal = Double(max(1, k.goal)), y = { (ml: Double) in floor - H * ml / goal }
        // výška hladiny a náklon na pružině
        let target = min(1.12, Double(k.ml + k.pour) / goal)
        vel += ((target - level) * 42 - vel * 9) * dt; level += vel * dt
        slopeV += ((tan(angle) - slope) * 70 - slopeV * 3.6) * dt; slope += slopeV * dt
        let n = h.count
        for i in 0..<n { v[i] += (-h[i] * 80 - v[i] * 2.6) * dt; h[i] += v[i] * dt }
        for _ in 0..<2 { for i in 0..<n {
            if i > 0 { v[i - 1] += (h[i] - h[i - 1]) * 0.2 }
            if i < n - 1 { v[i + 1] += (h[i] - h[i + 1]) * 0.2 }
        } }
        let top = floor - H * level, amp = min(1, level * 14)
        func surf(_ x: Double, _ m: Double = 1, _ ph: Double = 0) -> Double {
            let f = max(0, min(Double(n - 1), x / W * Double(n - 1))), i = Int(f), q = f - Double(i), hh = h[i] * (1 - q) + h[min(n - 1, i + 1)] * q
            return top + (hh * m + sin(x * 0.02 + now * 1.1 + ph) * 4 + sin(x * 0.041 - now * 1.4 + ph) * 2) * amp - (x - W / 2) * slope * (m < 1 ? 0.82 : 1) * amp
        }
        // odměrka
        for ml in stride(from: 100, through: max(k.goal + 200, 100), by: 100) {
            let yy = y(Double(ml)); if yy < Double(k.top) - 60 { break }
            let big = ml % 500 == 0, w = big ? 26.0 : 12.0
            ctx.fill(Path(CGRect(x: W - w, y: yy, width: w, height: 1.5)), with: .color(.white.opacity(big ? 0.5 : 0.28)))
        }
        // voda
        func body(_ m: Double, _ ph: Double) -> Path {
            var p = Path(); p.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: 0.0, through: W + 6, by: 6) { p.addLine(to: CGPoint(x: x, y: surf(x, m, ph))) }
            p.addLine(to: CGPoint(x: W, y: size.height)); p.closeSubpath(); return p
        }
        let front = body(1, 0)
        ctx.fill(body(0.5, 2), with: .color(C.blue.opacity(0.42)))
        ctx.fill(front, with: .linearGradient(Gradient(colors: [Color(hex: 0x3D95E4), C.blue, Color(hex: 0x0A3A6C)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: floor + 30)))
        ctx.drawLayer { g in
            g.clip(to: front)
            let c = CGPoint(x: W * 0.3 + sin(now / 1.8) * 40, y: top + 36)
            g.fill(Path(ellipseIn: CGRect(x: c.x - 260, y: c.y - 260, width: 520, height: 520)), with: .radialGradient(Gradient(colors: [.white.opacity(0.24), .clear]), center: c, startRadius: 4, endRadius: 250))
            if Double.random(in: 0...1) < dt * 2, level > 0.03 { bubbles.append(Bubble(x: .random(in: 0.05...0.95), y: 0, r: .random(in: 1.2...3.6), s: .random(in: 36...80))) }
            var rings = Path()
            bubbles = bubbles.compactMap { b in
                var b = b; b.y += b.s * dt; let bx = b.x * W + sin(now * 3 + b.r) * 3, by = floor + 16 - b.y
                if by < surf(bx) + b.r { return nil }
                rings.addEllipse(in: CGRect(x: bx - b.r, y: by - b.r, width: b.r * 2, height: b.r * 2)); return b
            }
            g.stroke(rings, with: .color(.white.opacity(0.5)), lineWidth: 1)
        }
        var line = Path()
        for x in stride(from: 0.0, through: W + 6, by: 6) { let p = CGPoint(x: x, y: surf(x)); x == 0 ? line.move(to: p) : line.addLine(to: p) }
        ctx.stroke(line, with: .color(Color(hex: 0xD6ECFF)), lineWidth: 2)
        for ml in stride(from: 500, through: k.goal, by: 500) {
            ctx.draw(Text(verbatim: "\(ml)").font(F.mono(13)).foregroundColor(.white.opacity(0.62)), at: CGPoint(x: W - 32, y: y(Double(ml)) + 1), anchor: .trailing)
        }
        // kolik bys měl mít teď
        if k.pace > 0, k.pace < k.goal {
            let py = y(Double(k.pace)); var t = Path(); t.move(to: CGPoint(x: W, y: py - 8)); t.addLine(to: CGPoint(x: W, y: py + 8)); t.addLine(to: CGPoint(x: W - 13, y: py)); t.closeSubpath()
            ctx.fill(t, with: .color(C.hot))
        }
        eyes(&ctx, now, dt, k, cx: W * 0.5, cy: max(Double(k.top) + 150, min(surf(W * 0.5) - 62, floor - 74)))
    }

    private func eyes(_ ctx: inout GraphicsContext, _ now: Double, _ dt: Double, _ k: Look, cx: Double, cy: Double) {
        if now > nextLook { tx = .random(in: 0...1) < 0.25 ? 0 : .random(in: -8...8); ty = k.thirsty ? 3 : .random(in: -3...3); nextLook = now + .random(in: 0.9...3.4) }
        if now > nextBlink { blinkAt = now; twice = .random(in: 0...1) < 0.22; nextBlink = now + (k.night ? 1.8 : 2.6) + .random(in: 0...3.2) }
        let fast = 1 - pow(0.0009, dt), slow = 1 - pow(0.004, dt)
        lx += (tx - lx) * fast; ly += (ty - ly) * fast
        let happy = now < joyUntil && now > wideUntil
        joy += ((happy ? 0.55 : k.done ? 0.42 : 0) - joy) * slow
        wide += ((now < wideUntil || k.pour > 0 ? 1 : 0) - wide) * slow
        sad += ((k.thirsty && !happy ? 1 : 0) - sad) * slow
        sleepy += ((k.night && !happy ? 1 : 0) - sleepy) * slow
        hopV += (-hop * 520 - hopV * 14) * dt; hop += hopV * dt
        let t = now - blinkAt, blink = t < (twice ? 0.36 : 0.17) ? abs(cos((t.truncatingRemainder(dividingBy: 0.17)) / 0.17 * .pi)) : 1
        let s = 1.75, P = 3.7 * s, w = 27 * s * (1 + wide * 0.12), hh = max(3 * s, 33 * s * blink * (1 + wide * 0.16)), r = min(w, hh) * 0.3
        let lid = sad * 0.24 + sleepy * 0.52, tilt = sad * 0.42 - sleepy * 0.1
        var core = Path(), glow = Path()
        for sd in [-1.0, 1.0] { for iy in -6...6 { for ix in -5...5 {
            let x = Double(ix) * P, y = Double(iy) * P, ax = abs(x), ay = abs(y)
            if ax > w / 2 || ay > hh / 2 || hypot(max(0, ax - w / 2 + r), max(0, ay - hh / 2 + r)) > r { continue }
            if y < -hh / 2 + lid * hh + tilt * x * sd { continue }
            if joy > 0.04, y > hh / 2 - joy * hh * 0.95 - joy * hh * 0.6 * (1 - pow(x / (w / 2), 2)) { continue }
            let c = CGPoint(x: sd * 22 * s + x + lx * s, y: y + ly * s + hop)
            glow.addEllipse(in: CGRect(x: c.x - 2.9 * s, y: c.y - 2.9 * s, width: 5.8 * s, height: 5.8 * s))
            core.addEllipse(in: CGRect(x: c.x - 1.35 * s, y: c.y - 1.35 * s, width: 2.7 * s, height: 2.7 * s))
        } } }
        ctx.drawLayer { g in
            g.translateBy(x: cx, y: cy); g.rotate(by: .radians(-atan(slope)))
            g.fill(glow, with: .color(C.linen.opacity(0.14))); g.fill(core, with: .color(C.linen))
        }
    }
}

struct Tank: View {
    let look: WaterSim.Look
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TimelineView(.animation(minimumInterval: Shot.name == nil ? 1 / 60 : 0.5, paused: phase == .background)) { t in
            Canvas(rendersAsynchronously: false) { ctx, size in
                _ = t.date
                WaterSim.shared.draw(&ctx, size, look)
            }
        }
        .accessibilityHidden(true)
        .onAppear { WaterSim.shared.startMotion() }
        .onDisappear { WaterSim.shared.stopMotion() }
        .onChange(of: phase) { _, p in p == .active ? WaterSim.shared.startMotion() : WaterSim.shared.stopMotion() }
    }
}
