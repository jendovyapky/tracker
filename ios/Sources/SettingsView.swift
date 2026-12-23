import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    @State private var key = ""
    @State private var showKey = false
    @State private var alert: String?
    @State private var confirmDelete = false
    @State private var importing = false
    @State private var share: Shared?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Pití") {
                    Stepper(value: Binding(get: { st.db.prefs.goal }, set: { v in st.setPrefs { $0.goal = v } }), in: 500...6000, step: 100) { row("Denní cíl", "\(st.db.prefs.goal) ml") }
                    ForEach(st.db.prefs.drinks) { d in NavigationLink { DrinkEdit(d: d, isNew: false) } label: { HStack { DrinkIcon(name: d.icon).foregroundStyle(C.sky).frame(width: 28); row(d.name, d.caf > 0 ? "\(d.ml) ml, \(d.caf) mg kofeinu" : "\(d.ml) ml") } } }
                        .onDelete { i in st.setPrefs { if $0.drinks.count > 1 { $0.drinks.remove(atOffsets: i) } } }.onMove { a, b in st.setPrefs { $0.drinks.move(fromOffsets: a, toOffset: b) } }
                    NavigationLink("Přidat nápoj") { DrinkEdit(d: DrinkDef(id: "d_\(Int(Date().timeIntervalSince1970))", name: "", ml: 330, icon: "bottle"), isNew: true) }
                }
                Section("Suplementy") {
                    ForEach(st.db.prefs.supps) { s in NavigationLink { SuppEdit(s: s, isNew: false) } label: { HStack(spacing: 12) { Pill(a: C.cap(s.cap).0, b: C.cap(s.cap).1).frame(width: 38, height: 18); row(s.name, s.times.joined(separator: ", ")) } } }
                        .onDelete { i in st.setPrefs { $0.supps.remove(atOffsets: i) } }.onMove { a, b in st.setPrefs { $0.supps.move(fromOffsets: a, toOffset: b) } }
                    NavigationLink("Přidat suplement") { SuppEdit(s: Supp(id: "c_\(Int(Date().timeIntervalSince1970))", name: "", times: ["09:00"], cap: st.db.prefs.supps.count % C.caps.count), isNew: true) }
                }
                Section {
                    time("Vstávám", \.wake); time("Chodím spát", \.sleep); time("Nový den začíná", \.dayStart)
                } header: { Text("Tvůj den") } footer: { Text("Co si zapíšeš po půlnoci před začátkem nového dne, patří ještě ke včerejšku. Tempo pití končí dvě hodiny před spaním.") }
                Section {
                    Toggle("Připomínat suplementy", isOn: ask(\.remindSupps)); Toggle("Připomínat pití", isOn: ask(\.remindWater))
                    if st.remindWater { Picker("Pití nejdřív po", selection: $st.every) { ForEach([60, 90, 120, 180], id: \.self) { Text($0 == 90 ? "1,5 hodiny" : $0 == 60 ? "hodině" : "\($0 / 60) hodinách").tag($0) } } }
                } header: { Text("Připomínky") } footer: { Text("Plánuje je přímo iPhone, fungují i bez internetu. Podržením upozornění zapíšeš dávku nebo pití bez otevření appky.") }
                cloud
                Section("Data") {
                    Button("Uložit zálohu") { if let u = st.export() { share = Shared(items: [u]) } }
                    Button("Načíst zálohu") { importing = true }
                }
                Section { } footer: {
                    VStack(spacing: 2) { Image("Logo").resizable().scaledToFit().frame(height: 60).foregroundStyle(C.linen); Text("verze \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") }.frame(maxWidth: .infinity)
                }
            }.listRowBackground(C.panel) }
            .font(F.ui(17)).scrollContentBackground(.hidden).background(C.back.ignoresSafeArea()).tint(C.sky)
            .navigationTitle("Nastavení").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { close() } } }
        }
        .environment(\.locale, Paper.cs).preferredColorScheme(.dark)
        .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) { Button("OK") {} }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            if case .success(let u) = r { let n = st.importFile(u); alert = n.map { "Načteno \($0) \(plural($0, "den", "dny", "dní")), spojeno s tím, co tu už bylo." } ?? "Tohle není záloha Trackerrru." }
        }
    }
    private func row(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).foregroundStyle(C.mute).font(F.ui(15)).multilineTextAlignment(.trailing) } }
    private func time(_ t: String, _ p: WritableKeyPath<Prefs, Int>) -> some View {
        let cal = Calendar.current
        return DatePicker(t, selection: Binding(get: { cal.date(bySettingHour: st.db.prefs[keyPath: p] / 60, minute: st.db.prefs[keyPath: p] % 60, second: 0, of: Date()) ?? Date() }, set: { d in
            let c = cal.dateComponents([.hour, .minute], from: d); var m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            if p == \Prefs.dayStart { m = min(m, 9 * 60) } // den nemůže začínat odpoledne
            st.setPrefs { $0[keyPath: p] = m }
        }), displayedComponents: .hourAndMinute)
    }
    private func ask(_ p: ReferenceWritableKeyPath<Store, Bool>) -> Binding<Bool> {
        Binding(get: { st[keyPath: p] }, set: { on in
            guard on else { st[keyPath: p] = false; return }
            Task { if await Reminders.ask() { st[keyPath: p] = true } else { alert = "Povol upozornění v Nastavení iPhonu, Trackerrr, Oznámení." } }
        })
    }
    @ViewBuilder private var cloud: some View {
        if st.cloudKey.isEmpty {
            Section {
                TextField("Klíč nebo odkaz z webové appky", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().font(F.mono(15))
                Button(busy ? "Připojuju…" : "Připojit a stáhnout data") {
                    guard let k = Store.cleanKey(key) else { alert = "Klíč má 24 znaků, třeba abcd-efgh-…"; return }
                    busy = true; Task { let ok = await st.connect(k); busy = false; alert = ok ? "Připojeno. Data z webu jsou tady." : "Cloud teď neodpovídá, zkus to za chvíli."; if ok { key = "" } }
                }.disabled(key.isEmpty || busy)
                Button("Založit nový cloud") { busy = true; Task { let ok = await st.connect(nil); busy = false; if !ok { alert = "Cloud teď neodpovídá, zkus to za chvíli." } } }.disabled(busy)
            } header: { Text("Soukromý cloud") } footer: { Text(st.syncError.isEmpty ? "Záloha pod tajným klíčem. Klíč najdeš ve webovém Trackerrru: Nastavení, Soukromý cloud, Další zařízení. Fotky jídel zůstávají jen v telefonu." : st.syncError) }
        } else {
            Section {
                row("Stav", st.sync == .ok ? "Uloženo" : st.sync == .busy ? "Ukládám…" : st.sync == .err ? "Čeká na internet" : "Zapnuto")
                Button(showKey ? stride(from: 0, to: 24, by: 4).map { i in String(Array(st.cloudKey)[i..<i + 4]) }.joined(separator: "-") : "Ukázat klíč") { showKey.toggle() }.font(showKey ? F.mono(14) : F.ui(17)).textSelection(.enabled)
                Button("Synchronizovat teď") { Task { await st.syncNow(full: true) } }
                Button("Odpojit tenhle telefon") { st.disconnect() }
                Button("Smazat data z cloudu", role: .destructive) { confirmDelete = true }
            } header: { Text("Soukromý cloud") } footer: { Text(st.syncError.isEmpty ? "Klíč nikomu neposílej, dá se s ním číst všechno kromě fotek." : st.syncError) }
            .confirmationDialog("Smazat všechna data z cloudu? V telefonu zůstanou, ostatní zařízení se odpojí.", isPresented: $confirmDelete, titleVisibility: .visible) { Button("Smazat z cloudu", role: .destructive) { Task { alert = await st.deleteCloud() ? "Cloud je smazaný." : "Nepovedlo se, zkus to znovu." } } }
        }
    }
}

struct DrinkEdit: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    @State var d: DrinkDef
    let isNew: Bool
    var body: some View {
        Form { Group {
            TextField("Název", text: $d.name)
            Stepper(String(d.ml) + " ml", value: $d.ml, in: 20...3000, step: d.ml < 200 ? 10 : 50)
            Section { Stepper(d.caf == 0 ? "Bez kofeinu" : "\(d.caf) mg kofeinu", value: $d.caf, in: 0...500, step: 10) } footer: { Text("Najdeš na obalu. Monster má 32 mg na 100 ml, espresso kolem 80 mg.") }
            Section("Ikonka") { HStack { ForEach(DrinkIcon.all, id: \.self) { i in Button { d.icon = i } label: { DrinkIcon(name: i).font(.system(size: 20)).frame(maxWidth: .infinity).frame(height: 48).background(d.icon == i ? C.blue : .clear, in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain).accessibilityLabel(i) } } }
        }.listRowBackground(C.panel) }
        .scrollContentBackground(.hidden).background(C.back.ignoresSafeArea()).navigationTitle(isNew ? "Nový nápoj" : d.name)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Uložit") { d.name = d.name.trimmingCharacters(in: .whitespaces); st.setPrefs { p in if let i = p.drinks.firstIndex(where: { $0.id == d.id }) { p.drinks[i] = d } else { p.drinks.append(d) } }; close() }.disabled(d.name.trimmingCharacters(in: .whitespaces).isEmpty) } }
    }
}

struct SuppEdit: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    @State var s: Supp
    let isNew: Bool
    var body: some View {
        Form { Group {
            TextField("Název", text: $s.name)
            Section("Kapsle") { HStack { ForEach(C.caps.indices, id: \.self) { i in Button { s.cap = i; Haptic.tick() } label: { Pill(a: C.cap(i).0, b: C.cap(i).1).frame(width: 40, height: 19).padding(.vertical, 12).padding(.horizontal, 4).background(s.cap == i ? .white.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain).accessibilityLabel("Barva \(i + 1)") } } }
            Section("Kdy") {
                ForEach(s.times.indices, id: \.self) { i in
                    DatePicker("\(i + 1). dávka", selection: Binding(get: { Calendar.current.date(bySettingHour: (toMins(s.times[i]) ?? 540) / 60, minute: (toMins(s.times[i]) ?? 540) % 60, second: 0, of: Date()) ?? Date() }, set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); s.times[i] = hhmm((c.hour ?? 0) * 60 + (c.minute ?? 0)) }), displayedComponents: .hourAndMinute)
                }
                Stepper("\(s.times.count)× denně", value: Binding(get: { s.times.count }, set: { s.times = Supp.defaults($0) }), in: 1...8)
            }
        }.listRowBackground(C.panel) }
        .scrollContentBackground(.hidden).background(C.back.ignoresSafeArea()).navigationTitle(isNew ? "Nový suplement" : s.name)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Uložit") { s.name = s.name.trimmingCharacters(in: .whitespaces); let c = st.clock; s.times.sort { c.order($0) < c.order($1) }; st.setPrefs { p in if let i = p.supps.firstIndex(where: { $0.id == s.id }) { p.supps[i] = s } else { p.supps.append(s) } }; close() }.disabled(s.name.trimmingCharacters(in: .whitespaces).isEmpty) } }
    }
}
