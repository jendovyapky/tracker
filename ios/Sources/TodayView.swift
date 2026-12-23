import SwiftUI

/* Dnes: nahoře nádoba s vodou, dole panel u palce (co čeká, platíčko, nápoje). */
struct TodayView: View {
    @EnvironmentObject private var st: Store
    @State private var panelTop: CGFloat = 560
    @State private var pour = 0
    @State private var settings = false
    @State private var custom: DrinkDef?

    private var k: String { st.today }
    var body: some View {
        let day = st.db.day(k), goal = st.db.goal(k), pace = st.db.pace(st.now, clock: st.clock), m = st.clock.order(st.clock.mins(st.now))
        ZStack(alignment: .top) {
            C.back.ignoresSafeArea()
            GeometryReader { g in
                let top = g.safeAreaInsets.top
                Tank(look: .init(ml: day.ml, goal: goal, pace: pace, floor: panelTop + 6, top: top + 96, pour: pour,
                                 thirsty: day.ml < pace - 400, night: m < st.clock.order(st.db.prefs.wake) || m > st.clock.order(st.db.prefs.sleep), done: day.ml >= goal))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .gesture(drag(g.size, floor: panelTop, top: top + 96, goal: goal))
                    .simultaneousGesture(SpatialTapGesture().onEnded { WaterSim.shared.poke($0.location.x / g.size.width); Haptic.tick() })
            }
            VStack(spacing: 0) {
                header(day, goal, pace)
                Spacer(minLength: 0)
                panel(day)
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $custom) { AmountSheet(drink: $0) }
        .onAppear { if Shot.name == "settings" { settings = true } }
    }

    private func drag(_ s: CGSize, floor: CGFloat, top: CGFloat, goal: Int) -> some Gesture {
        DragGesture(minimumDistance: 10).onChanged { v in
            let ml = Int(-v.translation.height / (floor - top) * CGFloat(goal)), snap = max(0, min(1500, ml / 50 * 50))
            if snap != pour { pour = snap; Haptic.tick() }
            let ex = Double(v.location.x - s.width / 2), ey = Double(v.location.y - floor)
            WaterSim.shared.look(ex / 16, ey / 60)
        }.onEnded { _ in if pour >= 50 { st.addWater(pour, "Voda") }; pour = 0 }
    }

    private func header(_ d: Day, _ goal: Int, _ pace: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Paper.date(k, "EEEE d. MMMM")).font(F.ui(16)).foregroundStyle(Color(hex: 0xCFD9E4))
                Spacer()
                let n = st.db.streak(k, clock: st.clock)
                if n > 1 { Text("\(n) \(plural(n, "den", "dny", "dní")) v řadě").font(F.ui(16)).foregroundStyle(Color(hex: 0xCFD9E4)) }
                Button { settings = true } label: { Image(systemName: "gearshape.fill").font(.system(size: 17)).frame(width: 44, height: 44) }.foregroundStyle(C.linen).accessibilityLabel("Nastavení")
            }
            .padding(.trailing, -10)
            Text(verbatim: "\(d.ml + pour)").font(F.dot(100)).tracking(-3).lineLimit(1).fixedSize().contentTransition(.numericText(value: Double(d.ml + pour))).animation(.spring(duration: 0.5), value: d.ml + pour)
                .frame(height: 84).foregroundStyle(.white).accessibilityLabel("Vypito \(d.ml) mililitrů")
            Text(pour > 0 ? "pusť a přidáš \(pour) ml" : d.ml >= goal ? "cíl \(goal) ml splněný" : "z \(goal) ml, " + (d.ml >= pace ? "držíš tempo" : "teď ti chybí \(pace - d.ml)")).font(F.ui(17)).foregroundStyle(Color(hex: 0xE2EDF8))
            if let h = st.hint { Text(h).font(F.ui(15, 500)).foregroundStyle(Color(hex: 0xFFB9BE)).padding(.top, 4) }
            if let u = st.undo, pour == 0 {
                Button(u.label) { st.runUndo() }.font(F.ui(15, 500)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 44).glass(22).buttonStyle(Press()).padding(.top, 10).transition(.opacity)
            }
        }
        .shadow(color: C.bg.opacity(d.ml >= goal * 4 / 5 ? 0.45 : 0), radius: 7)
        .padding(.horizontal, 24).allowsHitTesting(pour == 0).animation(.easeOut(duration: 0.2), value: st.undo)
    }

    private func panel(_ d: Day) -> some View {
        let sl = st.slots(k), due = sl.filter(st.isDue)
        return VStack(spacing: 10) {
            if !sl.isEmpty {
                HStack(spacing: 12) {
                    Text(dueText(sl, due)).font(F.ui(16)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    if !due.isEmpty {
                        Button(due.count > 1 ? (due.count == 2 ? "Vzít obě" : "Vzít vše") : "Vzít") { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { st.take(ids: due.map(\.id), day: k) } }
                            .font(F.ui(16, 600)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 44).background(C.red, in: Capsule()).buttonStyle(Press())
                    }
                }.frame(minHeight: 44).padding(.horizontal, 6)
                Blister(slots: sl)
            }
            drinks
        }
        .foregroundStyle(C.linen)
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)
        .background(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30).fill(LinearGradient(colors: [C.panel, C.panel2], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30).stroke(.white.opacity(0.14), lineWidth: 1).mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center)) }
                .shadow(color: .black.opacity(0.35), radius: 14, y: -6).ignoresSafeArea(edges: .bottom)
        }
        .background(GeometryReader { g in Color.clear.onAppear { panelTop = g.frame(in: .global).minY }.onChange(of: g.frame(in: .global).minY) { _, y in panelTop = y } })
    }
    private func dueText(_ all: [Slot], _ due: [Slot]) -> String {
        if !due.isEmpty { var n: [String] = []; for s in due where !n.contains(s.supp.name) { n.append(s.supp.name) }; return n.count > 3 ? "Čeká \(due.count) \(plural(due.count, "dávka", "dávky", "dávek"))" : "Čeká " + Planner.join(n) }
        if let x = all.first(where: { $0.state == .open }) { return "Další je \(x.supp.name) v \(x.time)" }
        return "Suplementy máš hotové"
    }

    private var drinks: some View {
        let ds = st.db.prefs.drinks
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ds) { d in
                    Button { st.drink(d) } label: {
                        HStack(spacing: 8) {
                            DrinkIcon(name: d.icon).font(.system(size: 17, weight: .medium))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(d.name).font(F.ui(15, 500)).lineLimit(1)
                                Text("\(d.ml) ml").font(F.ui(13)).foregroundStyle(.white.opacity(0.8))
                            }
                        }.frame(maxWidth: .infinity).frame(height: 52).background(C.blue, in: Capsule())
                    }
                    .buttonStyle(Press(scale: 0.93)).foregroundStyle(.white)
                    .contextMenu { Button("Jiné množství", systemImage: "slider.horizontal.3") { custom = d } }
                    .containerRelativeFrame(.horizontal) { w, _ in ds.count <= 3 ? (w - CGFloat(max(0, ds.count - 1)) * 8) / CGFloat(max(1, ds.count)) : (w - 24) / 3.3 }
                    .accessibilityLabel("Přidat \(d.name), \(d.ml) mililitrů")
                }
            }
        }.scrollClipDisabled().scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

// MARK: - platíčko

struct Blister: View {
    @EnvironmentObject private var st: Store
    let slots: [Slot]
    @State private var retime: Slot?
    var body: some View {
        let n = slots.count, cols = n <= 5 ? max(1, n) : min(5, (n + 1) / 2)
        VStack(spacing: 0) {
            ForEach(0..<((n + cols - 1) / cols), id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = r * cols + c
                        if i < n { pocket(slots[i]) } else { Color.clear.frame(maxWidth: .infinity) }
                        if c < cols - 1 { DashV().stroke(style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])).foregroundStyle(Color(hex: 0x7F8FA1).opacity(0.45)).frame(width: 1) }
                    }
                }.frame(height: 86)
            }
        }
        .padding(.horizontal, 4)
        .background(Foil().clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous)).shadow(color: .black.opacity(0.35), radius: 9, y: 6))
        .sheet(item: $retime) { TimeSheet(slot: $0, day: st.today) }
    }
    private func pocket(_ s: Slot) -> some View {
        let due = st.isDue(s), c = C.cap(s.supp.cap)
        var taken = false, skipped = false, time = s.time
        switch s.state { case .taken(let t): taken = true; time = hhmm(st.clock.mins(Date(timeIntervalSince1970: Double(t) / 1000))); case .skipped: skipped = true; case .open: break }
        return Button {
            withAnimation(.spring(duration: 0.45, bounce: 0.2)) { st.setSlot(s, day: st.today, s.state == .open ? .taken(0) : .open) }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if taken {
                        Crushed().fill(Color(hex: 0x0D2A49)).overlay(Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
                    } else {
                        Capsule().fill(.white.opacity(0.45)).overlay(Capsule().stroke(due ? C.red : .black.opacity(0.1), lineWidth: due ? 2.5 : 1))
                        Pill(a: c.0, b: c.1).frame(width: 44, height: 20).opacity(skipped ? 0.25 : 1).transition(.asymmetric(insertion: .opacity, removal: .offset(y: 30).combined(with: .scale(scale: 0.5)).combined(with: .opacity)))
                    }
                }.frame(width: 56, height: 32)
                Text(s.supp.name).font(F.ui(13, 600)).strikethrough(skipped).lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal, 2).frame(height: 17)
                Text(skipped ? "vynecháno" : time).font(F.mono(12.5, due ? 500 : 400)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 16).foregroundStyle(due ? Color(hex: 0xB80F20) : Color(hex: 0x42566F))
            }
            .foregroundStyle(C.ink.opacity(taken || skipped ? 0.6 : 1)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.92))
        .contextMenu {
            if s.state != .open { Button("Vrátit do platíčka", systemImage: "arrow.uturn.backward") { st.setSlot(s, day: st.today, .open) } }
            Button("Vzato v jiný čas", systemImage: "clock") { retime = s }
            if !skipped { Button("Dnes vynechat", systemImage: "forward.end") { st.setSlot(s, day: st.today, .skipped(0)) } }
        }
        .accessibilityLabel("\(s.supp.name), \(taken ? "vzato v \(time)" : skipped ? "vynecháno" : "v \(s.time)")")
    }
}
struct Pill: View {
    let a: Color, b: Color
    var body: some View {
        Capsule().fill(LinearGradient(stops: [.init(color: a, location: 0.5), .init(color: b, location: 0.5)], startPoint: .leading, endPoint: .trailing))
            .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.05), .black.opacity(0.22)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1.5)
    }
}
struct Foil: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xC9D3DE), Color(hex: 0xF3F6F9), Color(hex: 0xAEBCCB), Color(hex: 0xE8EDF2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { c, s in
                var p = Path(); for x in stride(from: -s.height, to: s.width, by: 6) { p.move(to: CGPoint(x: x, y: s.height)); p.addLine(to: CGPoint(x: x + s.height * 0.46, y: 0)) }
                c.stroke(p, with: .color(.white.opacity(0.3)), lineWidth: 1)
            }
        }
    }
}
struct Crushed: Shape {
    func path(in r: CGRect) -> Path {
        let p: [(CGFloat, CGFloat)] = [(4, 20), (14, 4), (28, 12), (42, 2), (57, 10), (72, 0), (86, 12), (97, 6), (100, 40), (94, 60), (99, 86), (84, 92), (70, 100), (55, 90), (40, 99), (26, 90), (12, 98), (0, 80), (7, 55)]
        var o = Path(); for (i, q) in p.enumerated() { let c = CGPoint(x: r.minX + q.0 / 100 * r.width, y: r.minY + q.1 / 100 * r.height); i == 0 ? o.move(to: c) : o.addLine(to: c) }
        o.closeSubpath(); return o
    }
}
struct DashV: Shape { func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.midX, y: 0)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); return p } }

// MARK: - malá okna

struct AmountSheet: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let drink: DrinkDef
    @State private var ml = 0.0
    var body: some View {
        VStack(spacing: 18) {
            Text(drink.name).font(F.ui(20, 600))
            Text(verbatim: "\(Int(ml)) ml").font(F.dot(54)).contentTransition(.numericText())
            Slider(value: $ml, in: 50...1500, step: 50).tint(C.sky)
            Button("Přidat") { st.addWater(Int(ml), drink.name, caf: drink.ml > 0 ? drink.caf * Int(ml) / drink.ml : 0); close() }.buttonStyle(Big(color: C.blue))
        }
        .padding(24).foregroundStyle(C.linen).presentationDetents([.height(290)]).presentationBackground(C.panel).presentationDragIndicator(.visible)
        .onAppear { ml = Double(drink.ml) }.onChange(of: ml) { _, _ in Haptic.tick() }
    }
}
struct TimeSheet: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let slot: Slot, day: String
    @State private var t = Date()
    var body: some View {
        VStack(spacing: 14) {
            Text("\(slot.supp.name): kdy sis ji vzal?").font(F.ui(18, 600))
            DatePicker("", selection: $t, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
            Button("Uložit") { st.setSlot(slot, day: day, .taken(0), at: st.clock.date(day, st.clock.mins(t))); close() }.buttonStyle(Big(color: C.red))
        }
        .padding(24).foregroundStyle(C.linen).presentationDetents([.height(380)]).presentationBackground(C.panel)
        .environment(\.locale, Paper.cs).onAppear { t = st.clock.date(day, toMins(slot.time) ?? 720) }
    }
}
struct Big: ButtonStyle {
    var color: Color, text: Color = .white
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(F.ui(18, 600)).foregroundStyle(on ? text : C.mute).frame(maxWidth: .infinity).frame(height: 54).background(on ? color : .white.opacity(0.08), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
