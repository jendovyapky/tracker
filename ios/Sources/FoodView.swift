import PhotosUI
import SwiftUI
import UIKit

/* Jídlo: kde, co, jak chutnalo. Účtenka se píše s tebou, nic není předvyplněné (průměry pak nelžou). */
struct Draft: Equatable {
    var id: MS = 0, place = "", detail = "", stars = 0, time = "", category = "", photo: UIImage?, hasPhoto = false
    var ready: Bool { !(place + detail).trimmingCharacters(in: .whitespaces).isEmpty && stars > 0 }
}

struct FoodView: View {
    @EnvironmentObject private var st: Store
    @State private var f = Draft()
    @State private var feed: CGFloat = 0
    @State private var places = false
    @State private var share: Shared?
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Text("Jídlo").font(F.ui(34, 600)).tracking(-0.7)
                    Spacer()
                    Button { places = true } label: { Label("Podniky", systemImage: "list.star").font(F.ui(16, 500)).padding(.horizontal, 16).frame(height: 44) }.glass(22).buttonStyle(Press())
                }.padding(.horizontal, 24).padding(.bottom, 12)
                printer
                FoodForm(f: $f, day: st.today).padding(.horizontal, 20).padding(.top, 20)
            }.padding(.top, 6).padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively).foregroundStyle(C.linen).bottomFade().background(C.back.ignoresSafeArea())
        // jakmile je vyplněno dost, tlačítko je vždycky po ruce
        .safeAreaInset(edge: .bottom) {
            if f.ready { Button("Vytisknout") { printIt() }.buttonStyle(Big(color: C.linen, text: C.ink)).padding(.horizontal, 20).padding(.bottom, 10).transition(.offset(y: 90).combined(with: .opacity)) }
        }
        .animation(.spring(duration: 0.35, bounce: 0.15), value: f.ready)
        .sheet(isPresented: $places) { PlacesView() }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .task { if Shot.name == "places" { try? await Task.sleep(for: .seconds(1)); places = true }; if Shot.name == "food" { f.place = "Takumi"; f.detail = "Ramen tonkotsu"; f.stars = 5 } }
    }

    private var lines: [Line] {
        var o = [Line("logo", .logo), Line("d", .pair(Paper.date(st.today, "d. M. yyyy"), st.nowTime, false)), Line("r", .rule)]
        o += Paper.meals(st, st.today, short: true)
        if !(f.place + f.detail).isEmpty || f.stars > 0 || f.photo != nil {
            if let p = f.photo, let t = Photos.thermal(p) { o.append(Line("np", .image(t))) }
            o.append(Line("n", .pair(f.detail.isEmpty ? (f.place.isEmpty ? "…" : f.place) : f.detail, f.stars > 0 ? "\(f.stars)/5" : "?/5", true)))
            o.append(Line("n2", .sub(f.detail.isEmpty ? "" : f.place, "teď")))
        } else if st.db.day(st.today).food.isEmpty { o.append(Line("e", .sub("Dnes zatím nic", ""))) }
        return o
    }
    private var printer: some View {
        VStack(spacing: -10) {
            Capsule().fill(Color(hex: 0x030810)).frame(height: 20).overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1)).padding(.horizontal, 20).zIndex(1)
            Receipt(lines: lines).padding(.horizontal, 38).offset(y: feed).mask(Rectangle().padding(.bottom, -200))
                .contextMenu { Button("Sdílet účtenku", systemImage: "square.and.arrow.up") { if let i = Paper.image(Paper.day(st, st.today, logo: true)) { share = Shared(items: [i]) } } }
        }
    }
    private func printIt() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        var m = Meal(id: 0, category: f.category.isEmpty ? FoodForm.auto(st.clock.mins(Date())) : f.category, place: f.place.trimmingCharacters(in: .whitespaces), detail: f.detail.trimmingCharacters(in: .whitespaces), emoji: "", stars: f.stars, time: f.time.isEmpty ? st.nowTime : f.time)
        m.emoji = Emoji.guess(m.detail) ?? Emoji.guess(m.place) ?? "🍽️"
        st.saveMeal(m, day: st.today, photo: f.photo); f = Draft()
        // papír vyjede po krocích jako z tiskárny
        guard !UIAccessibility.isReduceMotionEnabled else { Haptic.ok(); return }
        feed = -96
        Task { for i in 1...12 { try? await Task.sleep(for: .milliseconds(55)); withAnimation(.linear(duration: 0.04)) { feed = -96 + CGFloat(i) * 8 }; if i % 2 == 0 { Haptic.tick() } }; Haptic.ok() }
    }
}

struct FoodForm: View {
    @EnvironmentObject private var st: Store
    @Binding var f: Draft
    let day: String
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var other = false
    @FocusState private var focus: Int?
    static let cats = ["Snídaně", "Svačina", "Oběd", "Večeře"]
    static func auto(_ m: Int) -> String { m < 240 ? "Večeře" : m < 630 ? "Snídaně" : m < 900 ? "Oběd" : m < 1050 ? "Svačina" : "Večeře" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            field("Kde") {
                let p = st.db.places().sorted { ($0.n, $0.last) > ($1.n, $1.last) }.prefix(8).map(\.name), list = p.isEmpty ? ["Domácí", "Bageterie Boulevard", "McDonald's"] : p
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Jinde", other) { other = true; f.place = ""; focus = 1 }
                        ForEach(list, id: \.self) { n in chip(n, !other && f.place == n) { other = false; f.place = f.place == n ? "" : n } }
                    }
                }.scrollClipDisabled()
                if other || (!f.place.isEmpty && !list.contains(f.place)) { TextField("Název podniku", text: $f.place).focused($focus, equals: 1).modifier(Box(on: focus == 1)) }
            }
            field("Co") { TextField("Třeba kuřecí bageta", text: $f.detail).focused($focus, equals: 2).submitLabel(.done).modifier(Box(on: focus == 2)) }
            field("Jak chutnalo") {
                HStack(spacing: 7) { ForEach(1...5, id: \.self) { n in
                    Button { f.stars = f.stars == n ? 0 : n; Haptic.tick() } label: { Text("\(n)").font(F.dot(30)).frame(maxWidth: .infinity).frame(height: 62).background(f.stars == n ? C.red : .white.opacity(0.09), in: RoundedRectangle(cornerRadius: 17, style: .continuous)) }
                        .buttonStyle(Press()).accessibilityLabel("\(n) z 5")
                } }
                HStack { Text("už nikdy"); Spacer(); Text("ujde"); Spacer(); Text("hned znova") }.font(F.ui(14)).foregroundStyle(C.mute)
            }
            HStack(spacing: 10) {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Vyfotit", systemImage: "camera") { camera = true } }
                    PhotosPicker(selection: $pick, matching: .images) { Label("Vybrat z fotek", systemImage: "photo") }
                    if f.photo != nil { Button("Odebrat fotku", systemImage: "trash", role: .destructive) { f.photo = nil } }
                } label: { Label(f.photo == nil && !f.hasPhoto ? "Přidat fotku" : "Změnit fotku", systemImage: "camera.fill").font(F.ui(16, 500)).frame(maxWidth: .infinity).frame(height: 50).background(.white.opacity(0.09), in: Capsule()) }
                Menu { ForEach(Self.cats, id: \.self) { c in Button(c) { f.category = c } } } label: { Text(f.category.isEmpty ? Self.auto(st.clock.mins(st.now)) : f.category).font(F.ui(16, 500)).frame(maxWidth: .infinity).frame(height: 50).background(.white.opacity(0.09), in: Capsule()) }
            }.foregroundStyle(C.linen)
        }
        .onChange(of: pick) { _, p in Task { if let d = try? await p?.loadTransferable(type: Data.self), let i = UIImage(data: d) { f.photo = i } } }
        .fullScreenCover(isPresented: $camera) { Camera { if let i = $0 { f.photo = i }; camera = false }.ignoresSafeArea() }
    }
    private func field<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 8) { Text(t).font(F.ui(15)).foregroundStyle(C.mute); v() } }
    private func chip(_ t: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button { a(); Haptic.tick() } label: { Text(t).font(F.ui(16, on ? 600 : 400)).foregroundStyle(on ? C.ink : C.linen).padding(.horizontal, 17).frame(height: 44).background(on ? C.linen : .white.opacity(0.09), in: Capsule()) }.buttonStyle(Press())
    }
}
struct Box: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.font(F.ui(18, 500)).foregroundStyle(.white).tint(C.sky).padding(.horizontal, 16).frame(height: 52).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(C.sky, lineWidth: on ? 2 : 0)) }
}
struct Camera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Co { Co(done) }
    final class Co: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void; init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) { done(i[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}

/// oprava uloženého jídla
struct MealEdit: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let meal: Meal, day: String
    @State private var f = Draft()
    @State private var t = Date()
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    FoodForm(f: $f, day: day)
                    DatePicker("Čas", selection: $t, displayedComponents: .hourAndMinute).font(F.ui(17))
                    Button("Uložit") {
                        var m = meal; m.place = f.place; m.detail = f.detail; m.stars = f.stars; m.time = hhmm(st.clock.mins(t)); m.category = f.category.isEmpty ? FoodForm.auto(st.clock.mins(t)) : f.category
                        m.emoji = Emoji.guess(m.detail) ?? Emoji.guess(m.place) ?? "🍽️"; st.saveMeal(m, day: day, photo: f.photo); close()
                    }.buttonStyle(Big(color: C.linen, text: C.ink)).disabled((f.place + f.detail).isEmpty)
                    if meal.id != 0 { Button("Smazat jídlo", role: .destructive) { st.removeMeal(meal.id, day: day); close() }.font(F.ui(17, 500)).frame(height: 44) }
                }.padding(20)
            }.background(C.panel).foregroundStyle(C.linen).navigationTitle(meal.id == 0 ? "Nové jídlo" : "Upravit jídlo").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { close() } } }
        }
        .environment(\.locale, Paper.cs).presentationBackground(C.panel)
        .onAppear { f = Draft(id: meal.id, place: meal.place, detail: meal.detail, stars: meal.stars, time: meal.time, category: meal.category, hasPhoto: FileManager.default.fileExists(atPath: Photos.url(meal.id).path)); t = st.clock.date(day, toMins(meal.time) ?? 720) }
    }
}

/// žebříček podniků a hledání ve všech jídlech
struct PlacesView: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    @State private var q = ""
    var body: some View {
        NavigationStack {
            List { Group {
                if q.isEmpty {
                    Section("Kam se vracet") {
                        let l = st.db.places().sorted { ($0.avg ?? 0, $0.n) > ($1.avg ?? 0, $1.n) }
                        if l.isEmpty { Text("Zatím žádná jídla").foregroundStyle(C.mute) }
                        ForEach(l) { p in
                            HStack(spacing: 14) {
                                Text(p.emoji.isEmpty ? "🍽️" : p.emoji).font(.system(size: 28))
                                VStack(alignment: .leading) { Text(p.name).font(F.ui(17, 500)); Text("\(p.n)×, naposledy \(Paper.date(p.last, "d. M."))").font(F.ui(14)).foregroundStyle(C.mute) }
                                Spacer(); Text(p.avg.map { dec($0) } ?? "–").font(F.dot(30))
                            }.contentShape(Rectangle()).onTapGesture { q = p.name }
                        }
                    }
                } else {
                    let x = Emoji.fold(q)
                    ForEach(st.db.days.keys.sorted(by: >).flatMap { k in st.db.day(k).food.filter { Emoji.fold($0.place + " " + $0.detail).contains(x) }.map { (k, $0) } }, id: \.1.id) { k, m in
                        HStack { VStack(alignment: .leading) { Text(m.title).font(F.ui(17, 500)); Text("\(m.place), \(Paper.date(k, "d. M. yyyy"))").font(F.ui(14)).foregroundStyle(C.mute) }; Spacer(); Text(m.stars > 0 ? "\(m.stars)" : "–").font(F.dot(28)) }
                    }
                }
            }.listRowBackground(Color.white.opacity(0.06)) }
            .scrollContentBackground(.hidden).background(C.panel).searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Hledat jídlo nebo podnik").navigationTitle("Podniky").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { close() } } }
        }.presentationBackground(C.panel)
    }
}
