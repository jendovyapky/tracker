import SwiftUI

/* Dnes: kapka je hrdina, pod ní jedno číslo a pití na jedno ťuknutí. Níž suplementy, kofein a co už je zapsané. */
struct TodayView: View {
    @EnvironmentObject private var st: Store
    @State private var settings = false
    @State private var entry: Entry?

    private var k: String { st.today }
    var body: some View {
        let day = st.db.day(k), n = st.db.streak(k, clock: st.clock)
        NavigationStack {
            ScrollView {
                VStack(spacing: 30) {
                    VStack(spacing: 22) { hero(day); drinks }
                    if !st.db.prefs.supps.isEmpty { SuppCard(day: k) }
                    if day.caf > 0 { CaffeineCard() }
                    DayLog(day: k, entry: $entry)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .defaultScrollAnchor(Shot.name == "log" ? .bottom : .top).background(Color.black)
            .navigationTitle(Paper.date(k, "EEEE d. MMMM").capitalizedFirst).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if n > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 4) { Image(systemName: "flame.fill").foregroundStyle(C.now); Text("\(n)").font(F.num(17, .semibold)) }.fixedSize().padding(.horizontal, 6)
                            .accessibilityElement(children: .ignore).accessibilityLabel("\(n) \(plural(n, "den", "dny", "dní")) v řadě")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button { settings = true } label: { Image(systemName: "gearshape") }.tint(.white).accessibilityLabel("Nastavení") }
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .entrySheet($entry)
        .task {
            if Shot.name == "settings" { try? await Task.sleep(for: .seconds(1)); settings = true }
            if Shot.name == "amount" { try? await Task.sleep(for: .seconds(1)); entry = newDrop }
        }
    }
    private var newDrop: Entry { let d = st.db.prefs.drinks.first; return .drop(Drop(id: 0, amount: d?.ml ?? 250, type: d?.name ?? "Voda", time: st.nowTime), k) }

    private func hero(_ d: Day) -> some View {
        let goal = st.db.goal(k), pace = st.db.pace(st.now, clock: st.clock), m = st.clock.order(st.clock.mins(st.now)), behind = d.ml < pace && d.ml < goal
        let night = m < st.clock.order(st.db.prefs.wake) || m > st.clock.order(st.db.prefs.sleep)
        return VStack(spacing: 2) {
            DropView(look: .init(ml: d.ml, goal: goal, thirsty: d.ml < pace - 400, night: night)).frame(height: 300).padding(.horizontal, -16)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(num(d.ml)).font(F.num(60)).contentTransition(.numericText(value: Double(d.ml))).animation(.spring(duration: 0.5), value: d.ml)
                Text("ml").font(F.num(26, .semibold)).foregroundStyle(.secondary)
            }.accessibilityElement(children: .ignore).accessibilityLabel("Vypito \(d.ml) mililitrů z \(goal)")
            Text(d.ml >= goal ? "Cíl \(num(goal)) ml máš splněný" : behind ? "z \(num(goal)) ml, teď ti chybí \(num(pace - d.ml))" : "z \(num(goal)) ml, držíš tempo").font(.body).foregroundStyle(.secondary)
            if let h = st.hint { Text(h).font(.subheadline.weight(.medium)).foregroundStyle(C.now).padding(.top, 4).multilineTextAlignment(.center) }
        }.frame(maxWidth: .infinity)
    }

    private var drinks: some View {
        let ds = st.db.prefs.drinks
        return Group {
            if ds.count <= 3 { HStack(spacing: 10) { tiles(ds, nil) } }
            else { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { tiles(ds, 92) } }.scrollClipDisabled() }
        }
    }
    @ViewBuilder private func tiles(_ ds: [DrinkDef], _ w: CGFloat?) -> some View {
        ForEach(ds) { d in
            Button { st.drink(d) } label: {
                VStack(spacing: 3) {
                    DrinkIcon(name: d.icon, size: 21).foregroundStyle(DrinkIcon.color(d.icon, caf: d.caf)).frame(height: 28)
                    Text(num(d.ml)).font(F.num(19, .semibold))
                    Text(d.name).font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 4)
                }.frame(width: w).frame(maxWidth: w == nil ? .infinity : nil).frame(height: 92).card(22)
            }
            .buttonStyle(Press(scale: 0.93)).foregroundStyle(.white)
            .contextMenu { Button("Jiné množství", systemImage: "slider.vertical.3") { entry = .drop(Drop(id: 0, amount: d.ml, type: d.name, time: st.nowTime, caf: d.caf), k) } }
            .accessibilityLabel("Přidat \(d.name), \(d.ml) mililitrů")
        }
        Button { entry = newDrop } label: {
            VStack(spacing: 3) {
                Image(systemName: "plus").font(.system(size: 21, weight: .semibold)).foregroundStyle(C.blue).frame(height: 28)
                Text("Jinak").font(F.num(19, .semibold))
                Text("množství").font(.caption).foregroundStyle(.secondary)
            }.frame(width: w).frame(maxWidth: w == nil ? .infinity : nil).frame(height: 92).card(22)
        }.buttonStyle(Press(scale: 0.93)).foregroundStyle(.white).accessibilityLabel("Přidat jiné množství")
    }
}
