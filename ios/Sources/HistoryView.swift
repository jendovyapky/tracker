import SwiftUI

/* Historie: měsíc jako sklenice, pod ním účtenka vybraného dne. Řádek na účtence = ťuknout a opravit. */
struct HistoryView: View {
    @EnvironmentObject private var st: Store
    @EnvironmentObject private var router: Router
    @State private var sel = ""
    @State private var month = 0
    @State private var drop: DropRef?
    @State private var meal: MealRef?
    @State private var slot: Slot?
    @State private var share: Shared?
    struct DropRef: Identifiable { let drop: Drop, day: String; var id: MS { drop.id } }
    struct MealRef: Identifiable { let meal: Meal, day: String; var id: MS { meal.id } }

    private var k: String { sel.isEmpty ? st.today : sel }
    private var first: String {
        let c = st.clock, d = c.cal.dateComponents([.year, .month], from: c.noon(st.today)), a = c.cal.date(from: DateComponents(year: d.year, month: d.month, day: 1, hour: 12))!
        return c.fmt(c.cal.date(byAdding: .month, value: month, to: a)!)
    }
    private var days: [String] { let c = st.clock, n = c.cal.range(of: .day, in: .month, for: c.noon(first))!.count; return (0..<n).map { c.add(first, $0) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                head
                grid
                summary
                actions
                Receipt(lines: Paper.day(st, k, logo: false, drop: { drop = DropRef(drop: $0, day: k) }, meal: { meal = MealRef(meal: $0, day: k) }, slot: { slot = $0 }))
                    .padding(.horizontal, 8).id(k).transition(.offset(y: 40).combined(with: .opacity))
            }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 30)
        }
        .foregroundStyle(C.linen).bottomFade().background(C.back.ignoresSafeArea())
        .sheet(item: $drop) { DropEdit(drop: $0.drop, day: $0.day) }
        .sheet(item: $meal) { MealEdit(meal: $0.meal, day: $0.day) }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .sheet(isPresented: Binding(get: { router.week != nil }, set: { if !$0 { router.week = nil } })) { WeekView(day: router.week ?? st.today) }
        .confirmationDialog(slot.map { "\($0.supp.name), \($0.time)" } ?? "", isPresented: Binding(get: { slot != nil }, set: { if !$0 { slot = nil } }), titleVisibility: .visible, presenting: slot) { s in
            if s.state == .open || isSkipped(s) { Button("Vzato") { st.setSlot(s, day: k, .taken(0)) } }
            if !isSkipped(s) { Button("Vynecháno") { st.setSlot(s, day: k, .skipped(0)) } }
            if s.state != .open { Button("Vymazat záznam", role: .destructive) { st.setSlot(s, day: k, .open) } }
        }
        .task { if Shot.name == "week" { try? await Task.sleep(for: .seconds(1)); router.week = st.today } }
    }
    private func isSkipped(_ s: Slot) -> Bool { if case .skipped = s.state { return true }; return false }

    private var head: some View {
        HStack(spacing: 0) {
            Text(Paper.date(first, "LLLL" + (first.prefix(4) == st.today.prefix(4) ? "" : " yyyy")).capitalizedFirst).font(F.ui(34, 600)).tracking(-0.7)
            Spacer()
            Button { withAnimation(.spring(duration: 0.35)) { month -= 1 }; Haptic.tick() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Předchozí měsíc")
            Button { withAnimation(.spring(duration: 0.35)) { month += 1 }; Haptic.tick() } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(month >= 0).opacity(month >= 0 ? 0.3 : 1).accessibilityLabel("Další měsíc")
        }.font(.system(size: 18, weight: .semibold))
    }
    private var grid: some View {
        let c = st.clock, lead = (c.cal.component(.weekday, from: c.noon(first)) + 5) % 7
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7), spacing: 6) {
            ForEach(Array(["po", "út", "st", "čt", "pá", "so", "ne"].enumerated()), id: \.offset) { Text($0.element).font(F.ui(13)).foregroundStyle(C.mute) }
            ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 1).id("l\(i)") }
            ForEach(days, id: \.self) { d in glassDay(d) }
        }
    }
    private func glassDay(_ d: String) -> some View {
        let ml = st.db.day(d).ml, g = st.db.goal(d), f = min(1, Double(ml) / Double(max(1, g))), on = d == k, future = d > st.today
        let shape = UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 6)
        return Button { withAnimation(.spring(duration: 0.4, bounce: 0.15)) { sel = d }; Haptic.tick() } label: {
            ZStack(alignment: .bottom) {
                shape.fill(.white.opacity(0.07))
                GeometryReader { r in LinearGradient(colors: ml >= g && ml > 0 ? [Color(hex: 0x8CCAFF), Color(hex: 0x2F86D8)] : [Color(hex: 0x58A7EC), C.blue], startPoint: .top, endPoint: .bottom).frame(height: r.size.height * f).frame(maxHeight: .infinity, alignment: .bottom) }.clipShape(shape)
                Text("\(Int(d.suffix(2)) ?? 0)").font(F.ui(13, 500)).foregroundStyle(.white).padding(.bottom, 5)
            }
            .frame(height: 54).overlay(shape.stroke(on ? C.linen : .white.opacity(0.09), lineWidth: on ? 2 : 1))
        }.buttonStyle(Press(scale: 0.92)).disabled(future).opacity(future ? 0.35 : 1).accessibilityLabel("\(Paper.date(d, "d. MMMM")), \(ml) mililitrů")
    }
    private var summary: some View {
        let done = days.filter { $0 < st.today && st.db.days[$0] != nil }, hit = days.filter { st.db.day($0).ml >= st.db.goal($0) }.count
        let avg = done.isEmpty ? 0 : Double(done.reduce(0) { $0 + st.db.day($1).ml }) / Double(done.count) / 1000
        let sl = days.filter { $0 <= st.today && st.db.days[$0] != nil }.flatMap { d in st.slots(d).filter { d < st.today || st.isDue($0) || $0.state != .open } }
        let took = sl.filter { if case .taken = $0.state { return true }; return false }.count
        return HStack(alignment: .top) {
            stat("\(dec(avg)) l", "průměr za den"); Spacer(); stat("\(hit)", plural(hit, "splněný den", "splněné dny", "splněných dní")); Spacer(); stat(sl.isEmpty ? "–" : "\(took * 100 / sl.count) %", "vzatých dávek")
        }
    }
    private func stat(_ v: String, _ t: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(v).font(F.dot(30)); Text(t).font(F.ui(14)).foregroundStyle(C.mute) } }
    private var actions: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Pití", systemImage: "drop") { drop = DropRef(drop: Drop(id: 0, amount: 250, type: st.db.prefs.drinks.first?.name ?? "Voda", time: k == st.today ? st.nowTime : "12:00"), day: k) }
                Button("Jídlo", systemImage: "fork.knife") { meal = MealRef(meal: Meal(id: 0, category: "", place: "", detail: "", emoji: "", stars: 0, time: k == st.today ? st.nowTime : "12:00"), day: k) }
            } label: { act("Dopsat", "plus") }
            Button { router.week = k } label: { act("Týden", "scroll") }.buttonStyle(Press())
            Button { if let i = Paper.image(Paper.day(st, k, logo: true)) { share = Shared(items: [i]) } } label: { act("Sdílet", "square.and.arrow.up") }.buttonStyle(Press())
        }.foregroundStyle(C.linen)
    }
    private func act(_ t: String, _ i: String) -> some View { Label(t, systemImage: i).font(F.ui(15.5, 500)).lineLimit(1).frame(maxWidth: .infinity).frame(height: 46).background(.white.opacity(0.09), in: Capsule()) }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

/// oprava nebo dopsání pití, u minulých dnů s vlastním časem
struct DropEdit: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let drop: Drop, day: String
    @State private var type = ""
    @State private var ml = 250.0
    @State private var t = Date()
    var body: some View {
        VStack(spacing: 18) {
            Text(drop.id == 0 ? "Dopsat pití" : "Upravit pití").font(F.ui(20, 600))
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(st.db.prefs.drinks) { d in
                Button { type = d.name; ml = Double(d.ml) } label: { Text(d.name).font(F.ui(16, type == d.name ? 600 : 400)).foregroundStyle(type == d.name ? C.ink : C.linen).padding(.horizontal, 16).frame(height: 44).background(type == d.name ? C.linen : .white.opacity(0.09), in: Capsule()) }
            } } }.scrollClipDisabled()
            HStack { Text(verbatim: "\(Int(ml)) ml").font(F.dot(44)); Spacer(); DatePicker("", selection: $t, displayedComponents: .hourAndMinute).labelsHidden() }
            Slider(value: $ml, in: 50...1500, step: 50).tint(C.sky)
            Button("Uložit") {
                let def = st.db.prefs.drinks.first { $0.name == type }, caf = def.map { $0.caf * Int(ml) / max(1, $0.ml) } ?? (drop.amount > 0 ? drop.caf * Int(ml) / drop.amount : 0), time = hhmm(st.clock.mins(t))
                if drop.id == 0 { st.addWater(Int(ml), type, caf: caf, day: day, time: time) } else { var x = drop; x.type = type; x.amount = Int(ml); x.time = time; x.caf = caf; st.editWater(x, day: day) }
                close()
            }.buttonStyle(Big(color: C.blue))
            if drop.id != 0 { Button("Smazat", role: .destructive) { st.removeWater(drop.id, day: day); close() }.font(F.ui(17, 500)) }
        }
        .padding(24).foregroundStyle(C.linen).presentationDetents([.height(drop.id == 0 ? 350 : 400)]).presentationBackground(C.panel).environment(\.locale, Paper.cs)
        .onAppear { type = drop.type; ml = Double(drop.amount); t = st.clock.date(day, toMins(drop.time) ?? 720) }
    }
}

struct WeekView: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let day: String
    @State private var off = 0
    @State private var share: Shared?
    var body: some View {
        let mon = st.clock.add(st.clock.monday(day), off * 7)
        NavigationStack {
            ScrollView { Receipt(lines: Paper.week(st, mon)).padding(24) }.background(C.back.ignoresSafeArea()).navigationTitle("Týdenní účtenka").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { close() } }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { off -= 1 } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Předchozí týden")
                        Button { off += 1 } label: { Image(systemName: "chevron.right") }.disabled(st.clock.add(mon, 7) > st.today).accessibilityLabel("Další týden")
                        Button { if let i = Paper.image(Paper.week(st, mon)) { share = Shared(items: [i]) } } label: { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Sdílet")
                    }
                }
        }.sheet(item: $share) { ShareSheet(items: $0.items) }
    }
}
