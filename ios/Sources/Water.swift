import CoreMotion
import SwiftUI

/* Kapka: sklo, voda a obličej kreslí Drop.metal, tady je fyzika (hladina z pružin, náklon podle gyroskopu) a nálady. */
final class WaterSim {
    static let shared = WaterSim()
    static let n = 24
    private var h = [Double](repeating: 0, count: n), v = [Double](repeating: 0, count: n)
    private(set) var level = 0.0
    private var vel = 0.0, slope = 0.0, slopeV = 0.0, angle = 0.0, last: Double?
    private var lx = 0.0, ly = 0.0, tx = 0.0, ty = 0.0, nextLook = 0.0, nextBlink = 1.5, blinkAt = -10.0, twice = false
    private var joy = 0.0, sad = 0.0, wide = 0.0, sleepy = 0.0, joyUntil = 0.0, wideUntil = 0.0, hop = 0.0, hopV = 0.0
    private let start = Date().timeIntervalSinceReferenceDate
    private var clock: Double { Date().timeIntervalSinceReferenceDate - start }

    // MARK: senzor
    private let motion = CMMotionManager()
    func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive, !UIAccessibility.isReduceMotionEnabled else { return }
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            // telefon naležato nemá „dole“ → náklon plynule slábne
            let g = m.gravity, flat = min(1, hypot(g.x, g.y) / 0.45)
            self.angle = max(-0.55, min(0.55, atan2(g.x, -g.y))) * flat
            let a = m.userAcceleration.x
            if abs(a) > 0.12 { for i in self.v.indices { self.v[i] += a * 0.30 * (Double(i) / Double(Self.n - 1) - 0.5) } }
        }
    }
    func stopMotion() { motion.stopDeviceMotionUpdates(); angle = 0 }
    func fakeTilt(_ a: Double) { angle = a; slope = tan(a) }

    // MARK: reakce (jednotka = poloměr kapky)
    func splash(_ power: Double, at fx: Double = 0.5) {
        let c = Int(max(0, min(1, fx)) * Double(Self.n - 1))
        for i in -3...3 where v.indices.contains(c + i) { v[c + i] -= power * (1 - abs(Double(i)) / 4) }
    }
    func drank() { wideUntil = clock + 0.25; joyUntil = clock + 1.9; hopV = -240; splash(1.7) }
    func poke(_ fx: Double) { splash(0.9, at: fx); joyUntil = clock + 0.9; hopV = -150 }
    func settle(_ l: Double) { level = min(1, l); vel = 0 } // screenshoty

    struct Look: Equatable { var ml: Int, goal: Int, thirsty: Bool, night: Bool }
    struct Frame { var t: Float, level: Float, tilt: Float, x: Float, y: Float, lid: Float, joy: Float, sad: Float, h: [Float], hop: CGFloat }

    func step(_ k: Look) -> Frame {
        let now = clock, dt = min(0.033, max(0.001, now - (last ?? now))); last = now
        let done = k.ml >= k.goal
        vel += ((min(1, Double(k.ml) / Double(max(1, k.goal))) - level) * 42 - vel * 9) * dt; level += vel * dt
        slopeV += ((tan(angle) - slope) * 70 - slopeV * 3.6) * dt; slope += slopeV * dt
        let n = Self.n
        for i in 0..<n { v[i] += (-h[i] * 80 - v[i] * 2.6) * dt; h[i] += v[i] * dt }
        for _ in 0..<2 { for i in 0..<n {
            if i > 0 { v[i - 1] += (h[i] - h[i - 1]) * 0.35 }
            if i < n - 1 { v[i + 1] += (h[i] - h[i + 1]) * 0.35 }
        } }
        if now > nextLook { tx = .random(in: 0...1) < 0.3 ? 0 : .random(in: -0.9...0.9); ty = k.thirsty ? -0.6 : .random(in: -0.5...0.5); nextLook = now + .random(in: 0.9...3.4) }
        if now > nextBlink { blinkAt = now; twice = .random(in: 0...1) < 0.22; nextBlink = now + (k.night ? 1.8 : 2.6) + .random(in: 0...3.2) }
        let fast = 1 - pow(0.0009, dt), slow = 1 - pow(0.004, dt)
        lx += (tx - lx) * fast; ly += (ty - ly) * fast
        let happy = now < joyUntil && now > wideUntil
        joy += ((happy || done ? 1 : 0) - joy) * slow
        wide += ((now < wideUntil ? 1 : 0) - wide) * slow
        sad += ((k.thirsty && !happy ? 1 : 0) - sad) * slow
        sleepy += ((k.night && !happy ? 1 : 0) - sleepy) * slow
        hopV += (-hop * 520 - hopV * 14) * dt; hop += hopV * dt
        let t = now - blinkAt
        let blink = t < (twice ? 0.36 : 0.17) ? abs(cos(t.truncatingRemainder(dividingBy: 0.17) / 0.17 * .pi)) : 1
        let lid = max(0.06, blink * (1 + wide * 0.2) * (1 - sleepy * (1 - sad) * 0.55))
        let waves = h.map { Float(max(-0.22, min(0.22, $0))) }
        return Frame(t: Float(now), level: Float(level), tilt: Float(slope), x: Float(lx), y: Float(ly), lid: Float(lid), joy: Float(joy), sad: Float(sad), h: waves, hop: UIAccessibility.isReduceMotionEnabled ? 0 : hop)
    }
}

struct DropView: View {
    let look: WaterSim.Look
    @Environment(\.scenePhase) private var phase
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: Shot.name == nil ? 1 / 60 : 0.5, paused: phase == .background)) { t in
                drop(WaterSim.shared.step(look), g.size, t.date)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { WaterSim.shared.poke($0.location.x / g.size.width); Haptic.tick() })
        }
        .accessibilityHidden(true)
        .onAppear { WaterSim.shared.startMotion() }
        .onDisappear { WaterSim.shared.stopMotion() }
        .onChange(of: phase) { _, p in p == .active ? WaterSim.shared.startMotion() : WaterSim.shared.stopMotion() }
    }
    private func drop(_ f: WaterSim.Frame, _ s: CGSize, _ d: Date) -> some View {
        let q = max(-0.05, min(0.05, f.hop / 260))
        return Rectangle().fill(.white)
            .colorEffect(ShaderLibrary.waterDrop(.float2(s), .float(f.t), .float(f.level), .float(f.tilt), .float4(f.x, f.y, f.lid, f.joy), .float(f.sad), .floatArray(f.h)))
            .scaleEffect(x: 1 + q, y: 1 - q, anchor: .bottom)
            .offset(y: min(0, f.hop))
    }
}

/// obrys kapky pro kalendář; tvar odpovídá velké kapce
struct DropShape: Shape {
    func path(in r: CGRect) -> Path {
        let R = min(r.width / 2, r.height / 2.62), c = CGPoint(x: r.midX, y: r.maxY - R), top = c.y - 1.62 * R
        // tečny ze špičky ke kruhu
        let a: CGFloat = 0.62, px = cos(a) * R, py = c.y - sin(a) * R
        var p = Path()
        p.move(to: CGPoint(x: c.x - 0.12 * R, y: top + 0.10 * R))
        p.addQuadCurve(to: CGPoint(x: c.x + 0.12 * R, y: top + 0.10 * R), control: CGPoint(x: c.x, y: top - 0.07 * R))
        p.addLine(to: CGPoint(x: c.x + px, y: py))
        p.addArc(center: c, radius: R, startAngle: .radians(-Double(a)), endAngle: .radians(.pi + Double(a)), clockwise: false)
        p.closeSubpath()
        return p
    }
}
