import Charts
import SwiftUI

/* Společné díly pro Dnes i Historii: karta suplementů, kofein, zápis dne a okno na pití. */

/// co se dá otevřít a opravit
enum Entry: Identifiable {
    case drop(Drop, String), meal(Meal, String)
    var id: MS { switch self { case .drop(let d, _): return d.id; case .meal(let m, _): return m.id } }
}
extension View {
    func entrySheet(_ e: Binding<Entry?>) -> some View {
        sheet(item: e) { x in
            switch x {
            case .drop(let d, let k): WaterSheet(drop: d, day: k)
            case .meal(let m, let k): MealSheet(meal: m, day: k)
            }
        }
    }
}

// MARK: - suplementy

struct SuppCard: View {
    @EnvironmentObject private var st: Store
    let day: String
    @State private var retime: Slot?
    private func rank(_ s: Slot) -> Int { s.state != .open ? 2 : day < st.today || st.isDue(s) ? 0 : 1 }
    var body: some View {
        // co čeká je nahoře, hotové sjede dolů
        let sl = st.slots(day).enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        let due = day == st.today ? sl.filter(st.isDue) : [], took = sl.filter { if case .taken = $0.state { return true }; return false }.count
        VStack(spacing: 8) {
            Head("Suplementy") {
                if due.count > 1 {
                    Button("Vzít vše") { withAnimation(.spring(duration: 0.45, bounce: 0.12)) { st.take(ids: due.map(\.id), day: day) } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 36).background(C.deep, in: Capsule()).buttonStyle(Press())
                } else { Text("\(took) z \(sl.count)").font(F.num(17, .medium)).foregroundStyle(.secondary) }
            }
            VStack(spacing: 0) {
                ForEach(sl) { s in
                    row(s)
                    if s.id != sl.last?.id { Hair() }
                }
            }.padding(.vertical, 4).card()
        }
        .sheet(item: $retime) { TimeSheet(slot: $0, day: day) }
    }
    private func row(_ s: Slot) -> some View {
        let due = rank(s) == 0, past = day < st.today
        var taken = false, skipped = false, sub = due ? (past ? "Chybí, plán \(s.time)" : "Teď, plán \(s.time)") : "V \(s.time)"
        switch s.state {
        case .taken(let t): taken = true; sub = "Vzato v " + hhmm(st.clock.mins(Date(timeIntervalSince1970: Double(t) / 1000)))
        case .skipped: skipped = true; sub = "Vynecháno"
        case .open: break
        }
        return Button {
            withAnimation(.spring(duration: 0.45, bounce: 0.12)) { st.setSlot(s, day: day, s.state == .open ? .taken(0) : .open) }
        } label: {
            HStack(spacing: 14) {
                Pill(cap: s.supp.cap).rotationEffect(.degrees(-38)).frame(width: 40, height: 40).background(C.card2, in: Circle()).opacity(taken || skipped ? 0.45 : 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.supp.name).font(.body.weight(.medium)).foregroundStyle(taken || skipped ? Color.secondary : .white).lineLimit(1)
                    Text(sub).font(.subheadline).foregroundStyle(due && !past ? C.now : Color.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: taken ? "checkmark.circle.fill" : skipped ? "minus.circle.fill" : "circle").font(.system(size: 28, weight: due ? .medium : .light))
                    .foregroundStyle(taken ? AnyShapeStyle(C.blue) : AnyShapeStyle(due ? Color.white.opacity(0.75) : Color.white.opacity(0.3))).contentTransition(.symbolEffect(.replace))
            }.padding(.horizontal, 14).frame(minHeight: 62).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.985))
        .contextMenu {
            if s.state != .open { Button("Vrátit mezi nevzaté", systemImage: "arrow.uturn.backward") { st.setSlot(s, day: day, .open) } }
            Button("Vzato v jiný čas", systemImage: "clock") { retime = s }
            if !skipped { Button("Vynechat", systemImage: "forward.end") { st.setSlot(s, day: day, .skipped(0)) } }
        }
        .accessibilityLabel("\(s.supp.name), \(sub)")
    }
}

struct TimeSheet: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let slot: Slot, day: String
    @State private var t = Date()
    var body: some View {
        VStack(spacing: 14) {
            Text("Kdy sis ji vzal?").font(.title3.bold())
            Text(slot.supp.name).foregroundStyle(.secondary)
            DatePicker("", selection: $t, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
            Button("Uložit") { st.setSlot(slot, day: day, .taken(0), at: st.clock.date(day, st.clock.mins(t))); close() }.buttonStyle(Big())
        }
        .padding(24).presentationDetents([.height(400)]).presentationBackground(C.card).presentationDragIndicator(.visible)
        .environment(\.locale, Paper.cs).onAppear { t = st.clock.date(day, toMins(slot.time) ?? 720) }
    }
}

// MARK: - kofein

struct CaffeineCard: View {
    @EnvironmentObject private var st: Store
    private struct P: Identifiable { let t: Date, mg: Double; var id: Date { t } }
    var body: some View {
        let c = st.clock, a = c.date(st.today, st.db.prefs.wake), b = max(st.bedtime, a.addingTimeInterval(7200))
        let pts = stride(from: 0.0, through: 1, by: 1 / 48).map { q -> P in let t = a.addingTimeInterval(b.timeIntervalSince(a) * q); return P(t: t, mg: st.db.caffeine(at: t, clock: c)) }
        let left = Int(st.db.caffeine(at: b, clock: c).rounded()), high = left > Int(Caffeine.bedLimit), now = min(b, max(a, st.now))
        VStack(spacing: 8) {
            Head("Kofein") { Text("\(st.db.day(st.today).caf) mg").font(F.num(17, .medium)).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Teď v těle \(Int(st.db.caffeine(at: st.now, clock: c).rounded())) mg").font(.body.weight(.medium))
                    Text(high ? "Na spaní zbude asi \(left) mg, to už může rušit" : "Na spaní zbude asi \(left) mg, to je v klidu").font(.subheadline).foregroundStyle(high ? C.now : Color.secondary)
                }
                Chart {
                    ForEach(pts) { p in
                        AreaMark(x: .value("Čas", p.t), y: .value("mg", p.mg)).foregroundStyle(LinearGradient(colors: [C.caf.opacity(0.5), C.caf.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Čas", p.t), y: .value("mg", p.mg)).foregroundStyle(C.caf).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                    PointMark(x: .value("Čas", now), y: .value("mg", st.db.caffeine(at: now, clock: c))).foregroundStyle(.white).symbolSize(70)
                }
                .chartYAxis(.hidden)
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 4)) { v in AxisValueLabel { if let t = v.as(Date.self) { Text(hhmm(c.mins(t))).font(.caption).foregroundStyle(Color.secondary) } } } }
                .frame(height: 96)
            }.padding(16).card()
        }.environment(\.locale, Paper.cs)
    }
}

// MARK: - zápis dne

struct DayLog: View {
    @EnvironmentObject private var st: Store
    let day: String
    var title = "Dnes zapsáno"
    @Binding var entry: Entry?
    var body: some View {
        let d = st.db.day(day), c = st.clock
        let all = (d.water.map { (c.order($0.time), Entry.drop($0, day)) } + d.food.map { (c.order($0.time), Entry.meal($0, day)) }).sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
        VStack(spacing: 8) {
            Head(title) {
                Menu {
                    Button("Pití", systemImage: "drop") { entry = .drop(Drop(id: 0, amount: st.db.prefs.drinks.first?.ml ?? 250, type: st.db.prefs.drinks.first?.name ?? "Voda", time: day == st.today ? st.nowTime : "12:00"), day) }
                    Button("Jídlo", systemImage: "fork.knife") { entry = .meal(Meal(id: 0, category: "", place: "", detail: "", emoji: "", stars: 0, time: day == st.today ? st.nowTime : "12:00"), day) }
                } label: { Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 36, alignment: .trailing).contentShape(Rectangle()) }.accessibilityLabel("Dopsat")
            }
            VStack(spacing: 0) {
                if all.isEmpty { Text("Zatím nic").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                ForEach(all) { e in
                    Button { entry = e } label: { row(e).padding(.horizontal, 14).frame(minHeight: 62).contentShape(Rectangle()) }.buttonStyle(Press(scale: 0.985)).foregroundStyle(.white)
                        .contextMenu { Button("Smazat", systemImage: "trash", role: .destructive) { withAnimation(.spring(duration: 0.4)) { remove(e) } } }
                    if e.id != all.last?.id { Hair() }
                }
            }.padding(.vertical, 4).card()
        }
    }
    private func remove(_ e: Entry) { switch e { case .drop(let d, _): st.removeWater(d.id, day: day); case .meal(let m, _): st.removeMeal(m.id, day: day) } }
    @ViewBuilder private func row(_ e: Entry) -> some View {
        switch e {
        case .drop(let d, _):
            let icon = st.db.prefs.drinks.first { $0.name == d.type }?.icon ?? "drop"
            HStack(spacing: 14) {
                Badge(DrinkIcon.color(icon, caf: d.caf)) { DrinkIcon(name: icon) }
                VStack(alignment: .leading, spacing: 1) { Text(d.type).font(.body.weight(.medium)).lineLimit(1); Text(d.time).font(.subheadline).foregroundStyle(.secondary) }
                Spacer(minLength: 8)
                Text("\(num(d.amount)) ml").font(F.num(17, .medium)).foregroundStyle(.secondary)
            }
        case .meal(let m, _):
            HStack(spacing: 14) {
                MealThumb(meal: m, size: 40)
                VStack(alignment: .leading, spacing: 1) { Text(m.title).font(.body.weight(.medium)).lineLimit(1); Text(m.detail.isEmpty || m.place.isEmpty ? m.time : "\(m.time), \(m.place)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 8)
                if m.stars > 0 { Stars(n: m.stars) }
            }
        }
    }
}
struct MealThumb: View {
    let meal: Meal, size: CGFloat
    var body: some View {
        if let i = Photos.thumb(meal.id) {
            Image(uiImage: i).resizable().scaledToFill().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        } else {
            Text(meal.emoji.isEmpty ? "🍽️" : meal.emoji).font(.system(size: size * 0.55)).frame(width: size, height: size).background(C.card2, in: Circle())
        }
    }
}

// MARK: - pití: sklenice, kterou naplníš prstem

struct Tumbler: Shape {
    func path(in r: CGRect) -> Path {
        let i = r.width * 0.13, a = CGPoint(x: r.minX, y: r.minY), b = CGPoint(x: r.maxX, y: r.minY), c = CGPoint(x: r.maxX - i, y: r.maxY), d = CGPoint(x: r.minX + i, y: r.maxY)
        var p = Path(); p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addArc(tangent1End: b, tangent2End: c, radius: 14); p.addArc(tangent1End: c, tangent2End: d, radius: 30)
        p.addArc(tangent1End: d, tangent2End: a, radius: 30); p.addArc(tangent1End: a, tangent2End: b, radius: 14)
        p.closeSubpath(); return p
    }
}
struct Wave: Shape {
    var level: Double
    let phase: Double, amp: Double
    var animatableData: Double { get { level } set { level = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.maxY))
        let y = r.maxY - r.height * level
        for x in stride(from: r.minX, through: r.maxX + 4, by: 4) { p.addLine(to: CGPoint(x: x, y: y + sin(Double(x) * 0.030 + phase) * amp + sin(Double(x) * 0.052 - phase * 1.3) * amp * 0.5)) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath(); return p
    }
}

struct WaterSheet: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let drop: Drop, day: String
    @State private var type = ""
    @State private var ml = 250
    @State private var top = 1000
    @State private var t = Date()
    @State private var touched = false
    private var def: DrinkDef? { st.db.prefs.drinks.first { $0.name == type } }
    private var caf: Int { def.map { $0.caf * ml / max(1, $0.ml) } ?? (drop.amount > 0 ? drop.caf * ml / drop.amount : 0) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(num(ml)).font(F.num(56)).contentTransition(.numericText(value: Double(ml)))
                    Text("ml").font(F.num(24, .semibold)).foregroundStyle(.secondary)
                }.animation(.spring(duration: 0.3), value: ml)
                HStack(spacing: 26) {
                    step("minus", -50)
                    glass
                    step("plus", 50)
                }
                kinds
                HStack {
                    Text("Čas"); Spacer()
                    DatePicker("", selection: Binding(get: { t }, set: { t = $0; touched = true }), displayedComponents: .hourAndMinute).labelsHidden()
                }.padding(.horizontal, 16).frame(height: 56).card(18, sheet: true)
                Spacer(minLength: 0)
                Button(drop.id == 0 ? "Přidat" : "Uložit", action: save).buttonStyle(Big())
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
            .navigationTitle(drop.id == 0 ? "Přidat pití" : "Upravit pití").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { close() } label: { Image(systemName: "xmark") }.tint(.white).accessibilityLabel("Zavřít") }
                if drop.id != 0 { ToolbarItem(placement: .destructiveAction) { Button(role: .destructive) { st.removeWater(drop.id, day: day); close() } label: { Image(systemName: "trash") }.accessibilityLabel("Smazat") } }
            }
        }
        .environment(\.locale, Paper.cs).presentationDragIndicator(.visible).presentationDetents([.height(640), .large]).presentationBackground(C.card)
        .onAppear { type = drop.type; ml = drop.amount; top = max(1000, (drop.amount + 499) / 500 * 500); t = st.clock.date(day, toMins(drop.time) ?? 720) }
    }
    private func save() {
        // beze změny času se bere přesná chvíle zápisu
        if drop.id == 0 { st.addWater(ml, type, caf: caf, day: day, time: !touched && day == st.today ? nil : hhmm(st.clock.mins(t))) }
        else { var x = drop; x.type = type; x.amount = ml; x.time = hhmm(st.clock.mins(t)); x.caf = caf; st.editWater(x, day: day) }
        close()
    }
    private func set(_ v: Int) { let n = min(max(50, v), 3000); if n != ml { ml = n; Haptic.tick() } }
    private func step(_ i: String, _ d: Int) -> some View {
        Button { set(ml + d); if ml > top { top = (ml + 499) / 500 * 500 } } label: { Image(systemName: i).font(.system(size: 20, weight: .semibold)).frame(width: 52, height: 52).background(C.card3, in: Circle()) }
            .buttonStyle(Press(scale: 0.9)).foregroundStyle(.white).accessibilityLabel(d > 0 ? "Přidat 50 mililitrů" : "Ubrat 50 mililitrů")
    }
    private var glass: some View {
        let h: CGFloat = 230, col = DrinkIcon.color(def?.icon ?? "drop", caf: caf), fill = col == C.caf ? LinearGradient(colors: [Color(hex: 0xE0A871), Color(hex: 0x8A5630)], startPoint: .top, endPoint: .bottom) : C.water
        return ZStack {
            Tumbler().fill(.white.opacity(0.07))
            TimelineView(.animation(minimumInterval: Shot.name == nil ? 1 / 60 : 0.5)) { x in
                let ph = x.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) * 2, lv = Double(ml) / Double(top) * 0.94
                ZStack {
                    Wave(level: lv + 0.018, phase: ph + 2, amp: 3).fill(col.opacity(0.4))
                    Wave(level: lv, phase: ph, amp: 3).fill(fill)
                }.animation(.spring(duration: 0.45, bounce: 0.25), value: ml)
            }.clipShape(Tumbler())
            Tumbler().stroke(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            Capsule().fill(.white.opacity(0.16)).frame(width: 7, height: h * 0.5).rotationEffect(.degrees(-5)).offset(x: -56, y: -18)
        }
        .frame(width: 170, height: h).contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { set(Int((1 - $0.location.y / h) * CGFloat(top) / 0.94 / 50 + 0.5) * 50) })
        .accessibilityElement().accessibilityLabel("Množství").accessibilityValue("\(ml) mililitrů").accessibilityAdjustableAction { set(ml + ($0 == .increment ? 50 : -50)) }
    }
    private var kinds: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { ForEach(st.db.prefs.drinks) { d in Chip(d.name, on: type == d.name) { type = d.name; ml = d.ml; top = max(1000, (d.ml + 499) / 500 * 500) } } }
        }.scrollClipDisabled().scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

struct Chip: View {
    let title: String, on: Bool, act: () -> Void
    init(_ t: String, on: Bool, _ a: @escaping () -> Void) { title = t; self.on = on; act = a }
    var body: some View {
        Button { act(); Haptic.tick() } label: { Text(title).font(.body.weight(on ? .semibold : .regular)).foregroundStyle(on ? Color.black : .white).lineLimit(1).padding(.horizontal, 16).frame(height: 42).background(on ? Color.white : C.card3, in: Capsule()) }.buttonStyle(Press())
    }
}
