import PhotosUI
import SwiftUI
import UIKit

/* Jídlo: deník s fotkami a žebříček podniků. Zapisuje se v okně a na konci vyjede účtenka. */
struct FoodView: View {
    @EnvironmentObject private var st: Store
    @State private var mode = 0
    @State private var q = ""
    @State private var entry: Entry?
    private struct Item: Identifiable { let day: String, meal: Meal; var id: MS { meal.id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if q.isEmpty {
                        Picker("", selection: $mode) { Text("Deník").tag(0); Text("Podniky").tag(1) }.pickerStyle(.segmented).padding(.bottom, 6)
                        if mode == 0 { diary } else { places }
                    } else { found }
                }.padding(.horizontal, 16).padding(.bottom, 90)
            }
            .background(Color.black).navigationTitle("Jídlo").searchable(text: $q, prompt: "Jídlo nebo podnik").scrollDismissesKeyboard(.immediately)
        }
        .overlay(alignment: .bottomTrailing) {
            if q.isEmpty {
                Button { entry = .meal(Meal(id: 0, category: "", place: "", detail: "", emoji: "", stars: 0, time: st.nowTime), st.today) } label: {
                    Image(systemName: "plus").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white).frame(width: 60, height: 60).glass(tint: C.deep)
                }.buttonStyle(Press(scale: 0.92)).padding(.trailing, 18).padding(.bottom, 14).accessibilityLabel("Zapsat jídlo")
            }
        }
        .entrySheet($entry)
        .task {
            if Shot.name == "places" { mode = 1 }
            if Shot.name == "meal" || Shot.name == "printed" { try? await Task.sleep(for: .seconds(1)); entry = .meal(Meal(id: 0, category: "Oběd", place: "Takumi", detail: "Ramen tonkotsu", emoji: "", stars: 5, time: "14:32"), st.today) }
        }
    }

    @ViewBuilder private var diary: some View {
        let days = st.db.days.keys.filter { !st.db.day($0).food.isEmpty }.sorted(by: >)
        if days.isEmpty { ContentUnavailableView("Zatím žádné jídlo", systemImage: "fork.knife", description: Text("Zapiš první a appka si zapamatuje, kde ti chutnalo.")).padding(.top, 60) }
        ForEach(days, id: \.self) { d in
            Text(label(d)).font(.title3.bold()).padding(.horizontal, 4).padding(.top, 10)
            ForEach(st.db.day(d).food.sorted { st.clock.order($0.time) > st.clock.order($1.time) }) { m in card(m, d) }
        }
    }
    private func label(_ d: String) -> String { d == st.today ? "Dnes" : d == st.clock.add(st.today, -1) ? "Včera" : Paper.date(d, "EEEE d. MMMM").capitalizedFirst }
    private func card(_ m: Meal, _ d: String) -> some View {
        let img = Photos.thumb(m.id)
        return Button { entry = .meal(m, d) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let img { Color.clear.frame(height: 210).overlay { Image(uiImage: img).resizable().scaledToFill() }.clipped() }
                HStack(spacing: 14) {
                    if img == nil { MealThumb(meal: m, size: 48) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Text(m.detail.isEmpty || m.place.isEmpty ? "\(m.category) v \(m.time)" : "\(m.place), \(m.time)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if m.stars > 0 { Stars(n: m.stars, size: 13) }
                }.padding(14)
            }.background(C.card).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.98)).foregroundStyle(.white)
        .contextMenu { Button("Smazat", systemImage: "trash", role: .destructive) { withAnimation(.spring(duration: 0.4)) { st.removeMeal(m.id, day: d) } } }
    }

    @ViewBuilder private var places: some View {
        let l = st.db.places().sorted { ($0.avg ?? 0, $0.n) > ($1.avg ?? 0, $1.n) }
        if l.isEmpty { ContentUnavailableView("Zatím žádné podniky", systemImage: "mappin.and.ellipse", description: Text("U jídla vyplň, kde jsi byl.")).padding(.top, 60) } else {
            VStack(spacing: 0) {
                ForEach(Array(l.enumerated()), id: \.element.id) { i, p in
                    Button { q = p.name } label: {
                        HStack(spacing: 14) {
                            Text("\(i + 1)").font(F.num(17, .semibold)).foregroundStyle(i < 3 ? C.star : Color.secondary).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) { Text(p.name).font(.body.weight(.medium)).lineLimit(1); Text("\(p.n)×, naposledy \(Paper.date(p.last, "d. M."))").font(.subheadline).foregroundStyle(.secondary) }
                            Spacer(minLength: 8)
                            if let a = p.avg { Image(systemName: "star.fill").font(.system(size: 13)).foregroundStyle(C.star); Text(dec(a)).font(F.num(20, .semibold)) }
                        }.padding(.horizontal, 14).frame(minHeight: 64).contentShape(Rectangle())
                    }.buttonStyle(Press(scale: 0.985)).foregroundStyle(.white)
                    if i < l.count - 1 { Hair().padding(.leading, -16) }
                }
            }.padding(.vertical, 4).card()
        }
    }
    @ViewBuilder private var found: some View {
        let x = Emoji.fold(q), r = st.db.days.keys.sorted(by: >).flatMap { k in st.db.day(k).food.filter { Emoji.fold($0.place + " " + $0.detail).contains(x) }.map { Item(day: k, meal: $0) } }
        if r.isEmpty { ContentUnavailableView.search(text: q).padding(.top, 60) }
        ForEach(r) { i in
            Button { entry = .meal(i.meal, i.day) } label: {
                HStack(spacing: 14) {
                    MealThumb(meal: i.meal, size: 48)
                    VStack(alignment: .leading, spacing: 2) { Text(i.meal.title).font(.headline).lineLimit(1); Text("\(i.meal.place), \(Paper.date(i.day, "d. M. yyyy"))").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 8)
                    if i.meal.stars > 0 { Stars(n: i.meal.stars) }
                }.padding(14).card().contentShape(Rectangle())
            }.buttonStyle(Press(scale: 0.98)).foregroundStyle(.white)
        }
    }
}

/// nové jídlo i oprava; nic není předvyplněné, aby průměry nelhaly
struct MealSheet: View {
    @EnvironmentObject private var st: Store
    @Environment(\.dismiss) private var close
    let meal: Meal, day: String
    @State private var place = ""
    @State private var detail = ""
    @State private var stars = 0
    @State private var category = ""
    @State private var photo: UIImage?
    @State private var old: UIImage?
    @State private var t = Date()
    @State private var pick: PhotosPickerItem?
    @State private var library = false
    @State private var camera = false
    @State private var printed: Meal?
    @FocusState private var focus: Int?
    static let cats = ["Snídaně", "Svačina", "Oběd", "Večeře"], words = ["Už nikdy", "Nic moc", "Ujde", "Dobrý", "Hned znova"]
    static func auto(_ m: Int) -> String { m < 240 ? "Večeře" : m < 630 ? "Snídaně" : m < 900 ? "Oběd" : m < 1050 ? "Svačina" : "Večeře" }
    private var ready: Bool { !(place + detail).trimmingCharacters(in: .whitespaces).isEmpty && (stars > 0 || meal.id != 0) }

    var body: some View {
        if let p = printed { PrintView(lines: Paper.one(st, p, day: day)) { close() } } else { form }
    }
    private var form: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    photoBox
                    TextField("Co to bylo?", text: $detail).font(.title2.bold()).focused($focus, equals: 1).submitLabel(.done).padding(.horizontal, 16).frame(height: 60).card(18, sheet: true)
                    placeBox
                    rating
                    VStack(spacing: 0) {
                        HStack { Text("Chod"); Spacer(); Picker("", selection: $category) { ForEach(Self.cats, id: \.self) { Text($0).tag($0) } }.labelsHidden().tint(.secondary) }.padding(.leading, 16).padding(.trailing, 4).frame(height: 54)
                        Hair().padding(.leading, -52)
                        HStack { Text("Čas"); Spacer(); DatePicker("", selection: $t, displayedComponents: .hourAndMinute).labelsHidden() }.padding(.horizontal, 16).frame(height: 54)
                    }.card(18, sheet: true)
                }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { Button(meal.id == 0 ? "Zapsat" : "Uložit", action: save).buttonStyle(Big()).disabled(!ready).padding(.horizontal, 20).padding(.vertical, 10) }
            .navigationTitle(meal.id == 0 ? "Nové jídlo" : "Upravit jídlo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { close() } label: { Image(systemName: "xmark") }.tint(.white).accessibilityLabel("Zavřít") }
                if meal.id != 0 {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Účtenka", systemImage: "scroll") { printed = meal }
                            Button("Smazat jídlo", systemImage: "trash", role: .destructive) { st.removeMeal(meal.id, day: day); close() }
                        } label: { Image(systemName: "ellipsis") }.tint(.white).accessibilityLabel("Další")
                    }
                }
            }
        }
        .environment(\.locale, Paper.cs).presentationBackground(C.card)
        .photosPicker(isPresented: $library, selection: $pick, matching: .images)
        .onChange(of: pick) { _, p in Task { if let d = try? await p?.loadTransferable(type: Data.self), let i = UIImage(data: d) { photo = i } } }
        .fullScreenCover(isPresented: $camera) { Camera { if let i = $0 { photo = i }; camera = false }.ignoresSafeArea() }
        .onAppear {
            guard category.isEmpty else { return } // návrat z foťáku nesmí smazat rozepsané
            place = meal.place; detail = meal.detail; stars = meal.stars; t = st.clock.date(day, toMins(meal.time) ?? 720); old = meal.id == 0 ? nil : Photos.thumb(meal.id)
            category = Self.cats.contains(meal.category) ? meal.category : Self.auto(toMins(meal.time) ?? 720)
            if Shot.name == "printed" { Task { try? await Task.sleep(for: .seconds(1)); save() } }
        }
    }
    private var photoBox: some View {
        let img = photo ?? old
        return Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Vyfotit", systemImage: "camera") { camera = true } }
            Button("Vybrat z fotek", systemImage: "photo.on.rectangle") { library = true }
            if photo != nil { Button("Zahodit novou fotku", systemImage: "trash", role: .destructive) { photo = nil; pick = nil } }
        } label: {
            Color.clear.frame(height: img == nil ? 130 : 230).overlay {
                if let img { Image(uiImage: img).resizable().scaledToFill() }
                else { VStack(spacing: 8) { Image(systemName: "camera.fill").font(.system(size: 26)); Text("Přidat fotku").font(.subheadline.weight(.medium)) }.foregroundStyle(C.blue) }
            }.frame(maxWidth: .infinity).background(C.card2).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).contentShape(Rectangle())
        }.accessibilityLabel(img == nil ? "Přidat fotku" : "Změnit fotku")
    }
    private var placeBox: some View {
        let known = st.db.places().sorted { ($0.n, $0.last) > ($1.n, $1.last) }.prefix(8).map(\.name), list = known.isEmpty ? ["Domácí", "Bageterie Boulevard", "McDonald's"] : known
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) { Image(systemName: "mappin").font(.system(size: 20, weight: .medium)).foregroundStyle(.secondary); TextField("Kde?", text: $place).focused($focus, equals: 2).submitLabel(.done) }.padding(.horizontal, 16).frame(height: 54)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(list, id: \.self) { n in Chip(n, on: place == n) { place = place == n ? "" : n; focus = nil } } }.padding(.horizontal, 14)
            }.padding(.bottom, 14)
        }.card(18, sheet: true).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    private var rating: some View {
        VStack(spacing: 10) {
            Text(stars == 0 ? "Jak chutnalo?" : Self.words[stars - 1]).font(.headline).foregroundStyle(stars == 0 ? Color.secondary : .white).contentTransition(.opacity)
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { i in
                        Image(systemName: "star.fill").font(.system(size: 34)).foregroundStyle(i <= stars ? C.star : Color.white.opacity(0.14)).scaleEffect(i == stars ? 1.14 : 1).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .contentShape(Rectangle())
                // ťuknutí i přejetí prstem
                .gesture(DragGesture(minimumDistance: 0).onChanged { rate(Int($0.location.x / g.size.width * 5) + 1) })
            }.frame(height: 48)
            .accessibilityElement().accessibilityLabel("Hodnocení").accessibilityValue(stars == 0 ? "bez známky" : "\(stars) z 5").accessibilityAdjustableAction { rate(stars + ($0 == .increment ? 1 : -1)) }
        }.padding(.horizontal, 14).padding(.vertical, 16).card(18, sheet: true)
    }
    private func rate(_ v: Int) { let n = min(5, max(1, v)); guard n != stars else { return }; focus = nil; withAnimation(.spring(duration: 0.28, bounce: 0.4)) { stars = n }; Haptic.tick() }
    private func save() {
        focus = nil
        var m = meal; m.place = place.trimmingCharacters(in: .whitespaces); m.detail = detail.trimmingCharacters(in: .whitespaces); m.stars = stars; m.time = hhmm(st.clock.mins(t)); m.category = category
        m.emoji = Emoji.guess(m.detail) ?? Emoji.guess(m.place) ?? "🍽️"
        st.saveMeal(m, day: day, photo: photo)
        guard meal.id == 0 else { close(); return }
        // nové jídlo dostane id až při uložení
        if let x = st.db.day(day).food.max(by: { $0.id < $1.id }) { printed = x } else { close() }
    }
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
