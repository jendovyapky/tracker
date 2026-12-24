import SwiftUI
import UIKit

/* Účtenka: papír s utrženým koncem, vyjede z tiskárny a dá se sdílet jako obrázek. */
struct Line: Identifiable {
    enum Kind { case logo, rule, pair(String, String, Bool), sub(String, String), image(UIImage), title(String), gap }
    let id: String, kind: Kind
    init(_ id: String, _ kind: Kind) { self.id = id; self.kind = kind }
}

struct Torn: Shape {
    var tooth: CGFloat = 9
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - tooth))
        let n = max(6, Int(r.width / (tooth * 1.9))), w = r.width / CGFloat(n)
        for i in 0..<n { let x = r.maxX - CGFloat(i) * w; p.addLine(to: CGPoint(x: x - w / 2, y: r.maxY)); p.addLine(to: CGPoint(x: x - w, y: r.maxY - tooth)) }
        p.closeSubpath(); return p
    }
}

struct Receipt: View {
    let lines: [Line]
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(lines) { row($0.kind) }
        }
        .foregroundStyle(C.ink)
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 30)
        .background(C.paper).clipShape(Torn())
    }
    @ViewBuilder private func row(_ k: Line.Kind) -> some View {
        switch k {
        case .logo: Image("Logo").resizable().scaledToFit().frame(height: 62).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.bottom, 4).accessibilityLabel("Trackerrr")
        case .rule: Rectangle().fill(.clear).frame(height: 1.5).overlay(DashLine().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(Color(hex: 0x9A958A))).padding(.vertical, 5)
        case .pair(let a, let b, let bold):
            HStack(alignment: .firstTextBaseline, spacing: 10) { Text(a).lineLimit(2); Spacer(minLength: 4); Text(b).layoutPriority(1) }.font(F.mono(bold ? 16.5 : 15, bold ? 500 : 400))
        case .sub(let a, let b):
            HStack(alignment: .firstTextBaseline, spacing: 10) { Text(a).lineLimit(1); Spacer(minLength: 4); Text(b) }.font(F.mono(14)).foregroundStyle(Color(hex: 0x66625A))
        case .image(let i): Image(uiImage: i).renderingMode(.original).resizable().interpolation(.none).scaledToFit().frame(maxWidth: .infinity).padding(.vertical, 4)
        case .title(let s): Text(s).font(F.mono(17, 500)).frame(maxWidth: .infinity, alignment: .center)
        case .gap: Color.clear.frame(height: 4)
        }
    }
}
struct DashLine: Shape { func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); return p } }

enum Paper {
    static let cs = Locale(identifier: "cs_CZ")
    static func date(_ k: String, _ f: String) -> String { let d = DateFormatter(); d.locale = cs; d.dateFormat = f; return d.string(from: DayClock(start: 0).noon(k)) }
    static func rate(_ s: Int) -> String { s > 0 ? "\(s)/5" : "bez známky" }

    @MainActor static func meals(_ st: Store, _ k: String) -> [Line] {
        st.db.day(k).food.sorted { st.clock.order($0.time) < st.clock.order($1.time) }.flatMap { m -> [Line] in
            var o: [Line] = []
            if let i = Photos.thermal(m.id) { o.append(Line("i\(m.id)", .image(i))) }
            o.append(Line("m\(m.id)", .pair(m.title, rate(m.stars), true)))
            o.append(Line("p\(m.id)", .sub(m.detail.isEmpty ? m.category : (m.place.isEmpty ? m.category : m.place), m.time)))
            return o
        }
    }

    /// účtenka jednoho jídla
    @MainActor static func one(_ st: Store, _ m: Meal, day: String) -> [Line] {
        var o = [Line("logo", .logo), Line("d", .pair(date(day, "d. M. yyyy"), m.time, false)), Line("r1", .rule)]
        if let i = Photos.thermal(m.id) { o.append(Line("i", .image(i))) }
        o.append(Line("t", .pair(m.title, rate(m.stars), true)))
        o.append(Line("p", m.detail.isEmpty || m.place.isEmpty ? .sub(m.category, "") : .sub(m.place, m.category)))
        o.append(Line("r2", .rule))
        if let p = st.db.places().first(where: { $0.name.lowercased() == m.place.lowercased() }), let a = p.avg {
            o.append(Line("n", .sub("Návštěv celkem", "\(p.n)"))); o.append(Line("a", .sub("Průměr podniku", "\(dec(a))/5")))
        }
        if m.stars > 0 { o.append(Line("g", .gap)); o.append(Line("w", .title(MealSheet.words[m.stars - 1]))) }
        return o
    }

    /// účtenka dne
    @MainActor static func day(_ st: Store, _ k: String, logo: Bool) -> [Line] {
        let d = st.db.day(k), goal = st.db.goal(k), c = st.clock
        var o: [Line] = logo ? [Line("logo", .logo)] : []
        o.append(Line("d", .pair(date(k, "EEEE d. MMMM"), "", true))); o.append(Line("r1", .rule))
        for w in d.water.sorted(by: { c.order($0.time) < c.order($1.time) }) { o.append(Line("w\(w.id)", .pair("\(w.type), \(w.amount)", w.time, false))) }
        o.append(Line("ws", .pair("Pití", "\(d.ml) z \(goal)", true)))
        if d.caf > 0 { o.append(Line("cf", .sub("Kofein", "\(d.caf) mg"))) }
        if !d.food.isEmpty { o.append(Line("r2", .rule)); o += meals(st, k) }
        let sl = st.slots(k)
        if !sl.isEmpty {
            o.append(Line("r3", .rule))
            for s in sl {
                let v: String
                switch s.state { case .taken(let t): v = hhmm(c.mins(Date(timeIntervalSince1970: Double(t) / 1000))); case .skipped: v = "vynecháno"; case .open: v = k == st.today && !st.isDue(s) ? "v \(s.time)" : "chybí" }
                o.append(Line("s\(s.id)", .pair(s.supp.name, v, false)))
            }
        }
        if d.isEmpty { o.append(Line("e", .sub("Nic zapsáno", ""))) }
        return o
    }

    /// týdenní účtenka
    @MainActor static func week(_ st: Store, _ monday: String) -> [Line] {
        let c = st.clock, ks = (0..<7).map { c.add(monday, $0) }.filter { $0 <= st.today }
        // rozdělaný dnešek do průměru nepatří
        let full = ks.filter { $0 != st.today && st.db.days[$0] != nil }, use = full.isEmpty ? ks : full
        var o = [Line("logo", .logo), Line("t", .title("Týden \(date(monday, "d. M.")) až \(date(c.add(monday, 6), "d. M."))")), Line("r1", .rule)]
        for k in ks { let d = st.db.day(k); o.append(Line("d\(k)", .pair(date(k, "EEE d. M."), "\(d.ml) ml" + (d.ml >= st.db.goal(k) && d.ml > 0 ? " ✓" : ""), false))) }
        let avg = use.isEmpty ? 0 : use.reduce(0) { $0 + st.db.day($1).ml } / use.count
        o.append(Line("a", .pair("Průměr na den", "\(avg) ml", true)))
        o.append(Line("h", .sub("Splněný cíl", "\(ks.filter { st.db.day($0).ml >= st.db.goal($0) }.count) z \(ks.count) dní")))
        let caf = ks.reduce(0) { $0 + st.db.day($1).caf }; if caf > 0 { o.append(Line("c", .sub("Kofein", "\(caf) mg"))) }
        var got: [String: (Int, Int)] = [:], order: [String] = []
        for k in ks { for s in st.slots(k) where k < st.today || st.isDue(s) || s.state != .open {
            if got[s.supp.name] == nil { order.append(s.supp.name) }
            var g = got[s.supp.name] ?? (0, 0); g.1 += 1; if case .taken = s.state { g.0 += 1 }; got[s.supp.name] = g
        } }
        if !order.isEmpty { o.append(Line("r2", .rule)); for n in order { o.append(Line("s\(n)", .pair(n, "\(got[n]!.0) z \(got[n]!.1)", false))) } }
        let ms = ks.flatMap { st.db.day($0).food }
        if !ms.isEmpty {
            o.append(Line("r3", .rule)); o.append(Line("mc", .sub("Jídel zapsáno", "\(ms.count)")))
            if let b = ms.filter({ $0.stars > 0 }).max(by: { ($0.stars, $0.id) < ($1.stars, $1.id) }) {
                o.append(Line("bt", .pair("Jídlo týdne", rate(b.stars), true)))
                if let i = Photos.thermal(b.id) { o.append(Line("bi", .image(i))) }
                o.append(Line("bn", .sub(b.title, b.detail.isEmpty ? "" : b.place)))
            }
        }
        return o
    }

    @MainActor static func image(_ lines: [Line]) -> UIImage? {
        let r = ImageRenderer(content: Receipt(lines: lines).frame(width: 340).padding(28).background(Color(hex: 0x101113))); r.scale = 3
        return r.uiImage
    }
}

/// účtenka vyjede z tiskárny po krocích
struct PrintView: View {
    @Environment(\.dismiss) private var close
    let lines: [Line]
    var back: (() -> Void)?, next: (() -> Void)?, paged: Bool, done: (() -> Void)?
    init(lines: [Line], back: (() -> Void)? = nil, next: (() -> Void)? = nil, paged: Bool = false, done: (() -> Void)? = nil) { self.lines = lines; self.back = back; self.next = next; self.paged = paged; self.done = done }
    @State private var out: CGFloat = 0
    @State private var h: CGFloat = 600
    @State private var share: Shared?
    private static let rim = LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.28)], startPoint: .top, endPoint: .bottom)
    var body: some View {
        NavigationStack {
            ScrollView {
                ZStack(alignment: .top) {
                    Capsule().fill(Color(hex: 0x050505)).frame(height: 14).overlay(Capsule().stroke(Self.rim, lineWidth: 1)).padding(.horizontal, 6)
                    Receipt(lines: lines)
                        .background(GeometryReader { g in Color.clear.onAppear { h = g.size.height } })
                        .offset(y: (out - 1) * h).clipped().padding(.horizontal, 22).padding(.top, 7)
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button { if let i = Paper.image(lines) { share = Shared(items: [i]) } } label: { Label("Sdílet", systemImage: "square.and.arrow.up") }.buttonStyle(Big(color: C.card3))
                    if done != nil { Button("Hotovo", action: leave).buttonStyle(Big()) }
                }.padding(.horizontal, 20).padding(.vertical, 10)
            }
            .navigationTitle(paged ? "Týden" : "Účtenka").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(action: leave) { Image(systemName: "xmark") }.tint(.white).accessibilityLabel("Zavřít") }
                if paged {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { back?() } label: { Image(systemName: "chevron.left") }.tint(.white).accessibilityLabel("Předchozí týden")
                        Button { next?() } label: { Image(systemName: "chevron.right") }.tint(.white).disabled(next == nil).accessibilityLabel("Další týden")
                    }
                }
            }
        }
        .presentationBackground(C.card)
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .task { await feed() }
    }
    private func leave() { if let done { done() } else { close() } }
    private func feed() async {
        guard out == 0 else { return }
        guard Shot.name == nil, !UIAccessibility.isReduceMotionEnabled else { out = 1; return }
        try? await Task.sleep(for: .milliseconds(260))
        let n = Int(max(12, min(26, h / 24)))
        for i in 1...n {
            withAnimation(.linear(duration: 0.04)) { out = CGFloat(i) / CGFloat(n) }
            if i % 2 == 0 { Haptic.tick() }
            try? await Task.sleep(for: .milliseconds(46))
        }
        out = 1; Haptic.ok()
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}
struct Shared: Identifiable { let id = UUID(); let items: [Any] }
