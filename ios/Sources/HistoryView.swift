import Charts
import SwiftUI

/* Historie: měsíc z kapek, vybraný den se suplementy a zápisem, týden v grafu. Účtenky se dají vytisknout a sdílet. */
struct HistoryView: View {
    @EnvironmentObject private var st: Store
    @EnvironmentObject private var router: Router
    @State private var sel = ""
    @State private var month = 0
    @State private var entry: Entry?
    @State private var paper = false

    private var k: String { sel.isEmpty ? st.today : sel }
    private var first: String {
        let c = st.clock, d = c.cal.dateComponents([.year, .month], from: c.noon(st.today)), a = c.cal.date(from: DateComponents(year: d.year, month: d.month, day: 1, hour: 12))!
        return c.fmt(c.cal.date(byAdding: .month, value: month, to: a)!)
    }
    private var days: [String] { let c = st.clock, n = c.cal.range(of: .day, in: .month, for: c.noon(first))!.count; return (0..<n).map { c.add(first, $0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 30) {
                    calendar
                    VStack(spacing: 22) {
                        dayHead
                        if !st.slots(k).isEmpty { SuppCard(day: k) }
                        DayLog(day: k, title: "Zapsáno", entry: $entry)
                    }
                    WeekCard(day: k, pick: { choose($0) }) { router.week = k }
                }.padding(.horizontal, 16).padding(.bottom, 24)
            }.defaultScrollAnchor(Shot.name == "days" ? .bottom : .top).background(Color.black).navigationTitle("Historie")
        }
        .entrySheet($entry)
        .sheet(isPresented: $paper) { PrintView(lines: Paper.day(st, k, logo: true)) }
        .sheet(isPresented: Binding(get: { router.week != nil }, set: { if !$0 { router.week = nil } })) { WeekView(day: router.week ?? st.today) }
        .task { if Shot.name == "week" { try? await Task.sleep(for: .seconds(1)); router.week = st.today } }
    }
    private func choose(_ d: String) { guard d != k, d <= st.today else { return }; withAnimation(.spring(duration: 0.35)) { sel = d }; Haptic.tick() }

    // MARK: měsíc
    private var calendar: some View {
        VStack(spacing: 16) {
            HStack(spacing: 4) {
                Text(Paper.date(first, "LLLL" + (first.prefix(4) == st.today.prefix(4) ? "" : " yyyy")).capitalizedFirst).font(.title3.bold())
                Spacer()
                Button { month -= 1; Haptic.tick() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 36) }.accessibilityLabel("Předchozí měsíc")
                Button { month += 1; Haptic.tick() } label: { Image(systemName: "chevron.right").frame(width: 44, height: 36) }.disabled(month >= 0).accessibilityLabel("Další měsíc")
            }.font(.system(size: 17, weight: .semibold)).tint(.white).padding(.leading, 4)
            grid
            Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5)
            stats
        }.padding(16).card()
    }
    private var grid: some View {
        let c = st.clock, lead = (c.cal.component(.weekday, from: c.noon(first)) + 5) % 7
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 8) {
            ForEach(Array(["Po", "Út", "St", "Čt", "Pá", "So", "Ne"].enumerated()), id: \.offset) { Text($0.element).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
            ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 1).id("l\(i)") }
            ForEach(days, id: \.self) { cell($0) }
        }
    }
    private func cell(_ d: String) -> some View {
        let ml = st.db.day(d).ml, f = min(1, Double(ml) / Double(max(1, st.db.goal(d)))), on = d == k, future = d > st.today
        return Button { choose(d) } label: {
            VStack(spacing: 4) {
                ZStack {
                    DropShape().fill(.white.opacity(future ? 0.04 : 0.1))
                    C.water.mask(alignment: .bottom) { GeometryReader { r in Rectangle().frame(height: r.size.height * f).frame(maxHeight: .infinity, alignment: .bottom) } }.clipShape(DropShape())
                }.frame(width: 26, height: 33)
                Text("\(Int(d.suffix(2)) ?? 0)").font(F.num(14, on ? .bold : .medium)).foregroundStyle(on ? Color.black : future ? Color.white.opacity(0.25) : d == st.today ? C.blue : .white)
                    .frame(width: 26, height: 22).background(on ? Color.white : .clear, in: Capsule())
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(Press(scale: 0.9)).disabled(future).accessibilityLabel("\(Paper.date(d, "d. MMMM")), \(ml) mililitrů").accessibilityAddTraits(on ? .isSelected : [])
    }
    private var stats: some View {
        let done = days.filter { $0 < st.today && st.db.days[$0] != nil }, hit = days.filter { st.db.day($0).ml > 0 && st.db.day($0).ml >= st.db.goal($0) }.count
        let avg = done.isEmpty ? 0 : done.reduce(0) { $0 + st.db.day($1).ml } / done.count
        let sl = days.filter { $0 <= st.today && st.db.days[$0] != nil }.flatMap { d in st.slots(d).filter { d < st.today || st.isDue($0) || $0.state != .open } }
        let took = sl.filter { if case .taken = $0.state { return true }; return false }.count
        return HStack(alignment: .top, spacing: 0) {
            stat(avg == 0 ? "–" : dec(Double(avg) / 1000), "l", "za den")
            stat("\(hit)", "", plural(hit, "splněný den", "splněné dny", "splněných dní"))
            stat(sl.isEmpty ? "–" : "\(took * 100 / sl.count)", sl.isEmpty ? "" : "%", "vzatých dávek")
        }
    }
    private func stat(_ v: String, _ u: String, _ t: String) -> some View {
        VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) { Text(v).font(F.num(26)); Text(u).font(F.num(15, .semibold)).foregroundStyle(.secondary) }
            Text(t).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    // MARK: den
    private var dayHead: some View {
        let d = st.db.day(k), g = st.db.goal(k)
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(k == st.today ? "Dnes" : Paper.date(k, "EEEE d. MMMM").capitalizedFirst).font(.title2.bold())
                Text("\(num(d.ml)) z \(num(g)) ml").font(.body).foregroundStyle(d.ml >= g && d.ml > 0 ? C.blue : Color.secondary)
            }
            Spacer()
            Button { paper = true } label: { Label("Účtenka", systemImage: "scroll").font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40).background(C.card, in: Capsule()) }.buttonStyle(Press()).foregroundStyle(.white)
        }.padding(.horizontal, 4)
    }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

struct WeekCard: View {
    @EnvironmentObject private var st: Store
    let day: String, pick: (String) -> Void, open: () -> Void
    @State private var hit: String?
    init(day: String, pick: @escaping (String) -> Void, open: @escaping () -> Void) { self.day = day; self.pick = pick; self.open = open }
    var body: some View {
        let mon = st.clock.monday(day), ks = (0..<7).map { st.clock.add(mon, $0) }, goal = st.db.goal(day), use = ks.filter { $0 < st.today && st.db.days[$0] != nil }
        let avg = use.isEmpty ? st.db.day(day).ml : use.reduce(0) { $0 + st.db.day($1).ml } / use.count
        VStack(spacing: 8) {
            Head(mon == st.clock.monday(st.today) ? "Tento týden" : "Týden od \(Paper.date(mon, "d. M."))")
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Průměr na den").font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) { Text(num(avg)).font(F.num(30)); Text("ml").font(F.num(16, .semibold)).foregroundStyle(.secondary) }
                }
                Chart {
                    ForEach(ks, id: \.self) { d in
                        BarMark(x: .value("Den", d), y: .value("ml", st.db.day(d).ml), width: .ratio(0.62)).cornerRadius(7).foregroundStyle(C.water).opacity(d == day ? 1 : 0.45)
                    }
                    RuleMark(y: .value("Cíl", goal)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.white.opacity(0.45))
                }
                .chartXScale(domain: ks)
                .chartXAxis { AxisMarks { v in AxisValueLabel { if let s = v.as(String.self) { Text(Paper.date(s, "EE").capitalizedFirst).font(.caption.weight(s == day ? .bold : .regular)).foregroundStyle(s == day ? Color.white : .secondary) } } } }
                .chartYAxis { AxisMarks(position: .trailing, values: [goal]) { _ in AxisValueLabel { Text("cíl").font(.caption) } } }
                .chartXSelection(value: $hit).onChange(of: hit) { _, d in if let d { pick(d) } }
                .frame(height: 150)
                Button(action: open) {
                    HStack { Label("Týdenní účtenka", systemImage: "scroll"); Spacer(); Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary) }.font(.body.weight(.medium)).frame(height: 44).contentShape(Rectangle())
                }.buttonStyle(Press(scale: 0.985)).foregroundStyle(.white)
            }.padding(16).card()
        }
    }
}

struct WeekView: View {
    @EnvironmentObject private var st: Store
    let day: String
    @State private var off = 0
    var body: some View {
        let mon = st.clock.add(st.clock.monday(day), off * 7)
        PrintView(lines: Paper.week(st, mon), back: { off -= 1 }, next: st.clock.add(mon, 7) > st.today ? nil : { off += 1 }, paged: true).id(off)
    }
}
