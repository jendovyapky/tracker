import SwiftUI
import UIKit
import UserNotifications

@MainActor final class Router: ObservableObject {
    static let shared = Router()
    enum Tab: Hashable { case today, food, history }
    @Published var tab = Tab.today
    @Published var week: String?
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        F.register()
        UNUserNotificationCenter.current().delegate = NotifDelegate.shared
        return true
    }
}

@main struct TrackerrrApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store.shared
    @StateObject private var router = Router.shared
    @Environment(\.scenePhase) private var phase
    @State private var intro = Shot.name == nil
    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    var body: some Scene {
        WindowGroup {
            ZStack {
                TabView(selection: $router.tab) {
                    TodayView().tabItem { Label("Dnes", systemImage: "drop.fill") }.tag(Router.Tab.today)
                    FoodView().tabItem { Label("Jídlo", systemImage: "fork.knife") }.tag(Router.Tab.food)
                    HistoryView().tabItem { Label("Historie", systemImage: "calendar") }.tag(Router.Tab.history)
                }.tint(C.blue)
                Toast()
                if intro { Intro { withAnimation(.easeOut(duration: 0.35)) { intro = false } }.transition(.opacity).zIndex(5) }
            }
            .environmentObject(store).environmentObject(router).preferredColorScheme(.dark)
            .onReceive(timer) { store.now = $0 }
            .onChange(of: phase) { _, p in if p == .active { store.now = Date(); store.reschedule(); Task { await store.refresh() } } }
            .onAppear { Shot.run(); if Shot.name == nil { Task { await store.refresh() } } }
        }
    }
}

/// vrácení poslední změny, plave nad lištou
struct Toast: View {
    @EnvironmentObject private var st: Store
    @EnvironmentObject private var router: Router
    var body: some View {
        VStack {
            Spacer()
            if let u = st.undo {
                Button { withAnimation(.spring(duration: 0.4)) { st.runUndo() } } label: { Label(u.label, systemImage: "arrow.uturn.backward").font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 46).glass() }
                    .buttonStyle(Press()).padding(.bottom, router.tab == .food ? 134 : 66).transition(.offset(y: 24).combined(with: .opacity))
            }
        }.animation(.spring(duration: 0.4, bounce: 0.15), value: st.undo)
    }
}

/// logo na černé, jen při studeném startu, ťuknutím zmizí
struct Intro: View {
    let done: () -> Void
    @State private var on = false
    var body: some View {
        Color.black.ignoresSafeArea()
            .overlay { Image("Logo").resizable().scaledToFit().frame(width: 230).foregroundStyle(.white).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.92) }
            .onTapGesture(perform: done)
            .task { withAnimation(.spring(duration: 0.5)) { on = true }; try? await Task.sleep(for: .milliseconds(850)); done() }
            .accessibilityHidden(true)
    }
}

/* Screenshoty ze simulátoru v CI: „-shot <obrazovka>“ naplní appku ukázkovými daty. Na telefonu se to nikdy nespustí. */
@MainActor enum Shot {
    nonisolated static var name: String? { UserDefaults.standard.string(forKey: "shot") }
    static func run() {
        guard let n = name else { return }
        let st = Store.shared, c = DayClock(start: 240), today = c.key(Date())
        var db = DB(); db.prefs.updatedAt = 1
        db.prefs.supps = [Supp(id: "m", name: "Multivitamin", times: ["09:00", "15:00"], cap: 0), Supp(id: "o", name: "Omega 3", times: ["13:00"], cap: 1), Supp(id: "e", name: "Trávicí enzymy", times: ["13:00"], cap: 2), Supp(id: "k", name: "Kreatin", times: ["21:00"], cap: 3)]
        var id: MS = 1_700_000_000_000; func nid() -> MS { id += 1; return id }
        let foods = [("Domácí", "Vejce se slaninou", 5), ("Bageterie Boulevard", "Kuřecí bageta", 4), ("Takumi", "Ramen tonkotsu", 5), ("Sushi Time", "Losos nigiri", 5), ("Domácí", "Svíčková", 4), ("McDonald's", "Big Mac", 3)]
        for i in 1...40 {
            let k = c.add(today, -i); var d = Day()
            let mls: [[Int]] = [[900, 500, 700], [250, 900, 950], [900, 250, 350], [900, 900, 500]]
            for j in 0..<3 { let ml = mls[i % 4][j]; let kind = ml == 500 ? "Monster" : (ml == 900 ? "Stanley" : "Voda"); d.water.append(Drop(id: nid(), amount: ml, type: kind, time: ["08:20", "12:40", "18:10"][j], caf: ml == 500 ? 160 : 0)) }
            let f = foods[i % 6]; d.food = [Meal(id: nid(), category: "Oběd", place: f.0, detail: f.1, emoji: Emoji.guess(f.1) ?? "", stars: f.2, time: "12:30")]
            for s in db.prefs.supps { for x in s.times.indices where (i * 3 + x) % 7 != 4 { d.doses.append(Dose(id: nid(), supp: s.id, slot: x, skip: false)) } }
            d.snap = Snap(at: 1, goal: 2100, plan: db.prefs.supps); db.days[k] = d
        }
        var d = Day()
        d.water = [Drop(id: nid(), amount: 250, type: "Voda", time: "08:20"), Drop(id: nid(), amount: 500, type: "Monster", time: "10:05", caf: 160), Drop(id: nid(), amount: n == "full" ? 1500 : 400, type: "Voda", time: "12:45")]
        d.food = [Meal(id: nid(), category: "Snídaně", place: "Domácí", detail: "Vejce se slaninou", emoji: "🍳", stars: 5, time: "08:10"), Meal(id: nid(), category: "Oběd", place: "Bageterie Boulevard", detail: "Kuřecí bageta", emoji: "🥖", stars: 4, time: "12:40")]
        d.doses = [Dose(id: MS(c.date(today, 552).timeIntervalSince1970 * 1000), supp: "m", slot: 0, skip: false)]
        if n == "full" { for s in db.prefs.supps { for x in s.times.indices where !(s.id == "m" && x == 0) { d.doses.append(Dose(id: MS(c.date(today, toMins(s.times[x])! + 4).timeIntervalSince1970 * 1000) + MS(s.name.count), supp: s.id, slot: x, skip: false)) } } }
        d.snap = Snap(at: 2, goal: 2100, plan: db.prefs.supps); db.days[today] = d
        st.replaceAll(db); st.now = c.date(today, 14 * 60 + 32)
        Photos.save(plate(), d.food[1].id)
        WaterSim.shared.settle(Double(d.ml) / 2100)
        if n == "tilt" { WaterSim.shared.fakeTilt(0.3) }
        Router.shared.tab = ["food", "places", "meal", "printed"].contains(n) ? .food : ["history", "days", "week"].contains(n) ? .history : .today
        try? "ok".write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("shot-\(n)"), atomically: true, encoding: .utf8)
    }
    /// kreslený talíř jako zkušební fotka
    private static func plate() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).image { c in
            let g = c.cgContext
            func el(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ k: UInt32) { UIColor(Color(hex: k)).setFill(); g.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h)) }
            func bar(_ y: CGFloat, _ h: CGFloat, _ r: CGFloat, _ k: UInt32) { UIColor(Color(hex: k)).setFill(); UIBezierPath(roundedRect: CGRect(x: 250, y: y, width: 400, height: h), cornerRadius: r).fill() }
            UIColor(Color(hex: 0x5B4030)).setFill(); g.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
            el(150, 0, 600, 600, 0x3F2B20); el(160, -8, 580, 580, 0xF3EEE4); el(220, 52, 460, 460, 0xE4DCCD)
            bar(330, 90, 45, 0xC27A32); bar(300, 50, 25, 0x7FA63F); bar(272, 46, 22, 0xD94F3A); bar(180, 110, 55, 0xDB9442); bar(192, 34, 17, 0xEDB56A)
        }
    }
}
