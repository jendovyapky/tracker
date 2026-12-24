import SwiftUI
import UIKit
import UserNotifications

/* Stav appky: data v telefonu (Application Support/trackerrr.json), soukromý cloud a připomínky. */
@MainActor final class Store: ObservableObject {
    static let shared = Store()

    enum Sync { case off, busy, ok, err }
    struct Undo: Equatable { let label: String; let id: UUID; static func == (a: Undo, b: Undo) -> Bool { a.id == b.id } }

    @Published private(set) var db = DB()
    @Published var now = Date()
    @Published var sync = Sync.off
    @Published var undo: Undo?
    @Published var hint: String?
    @Published var syncError = ""
    private var undoWork: (() -> Void)?
    private var dirty = Set<String>()
    private var upload: Task<Void, Never>?
    private var syncing = false, again = false
    private let file: URL
    private let ud = UserDefaults.standard

    // místní nastavení (neposílá se)
    @Published var remindSupps: Bool { didSet { ud.set(remindSupps, forKey: "remindSupps"); reschedule() } }
    @Published var remindWater: Bool { didSet { ud.set(remindWater, forKey: "remindWater"); reschedule() } }
    @Published var every: Int { didSet { ud.set(every, forKey: "every"); reschedule() } }
    @Published private(set) var cloudKey: String

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("trackerrr.json")
        remindSupps = ud.bool(forKey: "remindSupps"); remindWater = ud.bool(forKey: "remindWater"); every = ud.object(forKey: "every") as? Int ?? 120
        cloudKey = Keychain.get("cloud") ?? ""
        dirty = Set(ud.stringArray(forKey: "dirty") ?? [])
        if let d = try? Data(contentsOf: file), let j = (try? JSONSerialization.jsonObject(with: d)) as? JSON { db = DB(j) }
    }

    var clock: DayClock { DayClock(start: db.prefs.dayStart) }
    var today: String { clock.key(now) }
    private var lastID: MS = 0
    private func newID() -> MS { lastID = max(MS(Date().timeIntervalSince1970 * 1000), lastID + 1); return lastID }
    var nowTime: String { hhmm(clock.mins(Date())) }

    // MARK: - změny

    private func change(_ k: String, _ f: (inout Day) -> Void) {
        var d = db.day(k); f(&d)
        // cíl a plán dne se zapíšou k němu; minulé dny si nechávají ty svoje
        if k == today || d.snap == nil { d.snap = Snap(at: newID(), goal: db.prefs.goal, plan: k == today ? db.prefs.supps : (d.snap?.plan ?? db.prefs.supps)) }
        if d.isEmpty { db.days[k] = nil } else { db.days[k] = d }
        dirty.insert(k); commit()
    }
    private func commit() {
        db.lastUpdated = MS(Date().timeIntervalSince1970 * 1000)
        save(); reschedule()
        guard !cloudKey.isEmpty else { return }
        upload?.cancel()
        upload = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { await syncNow() } }
    }
    private func save() {
        ud.set(Array(dirty), forKey: "dirty")
        guard let d = try? JSONSerialization.data(withJSONObject: db.json()) else { return }
        try? d.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func offerUndo(_ label: String, _ f: @escaping () -> Void) {
        let u = Undo(label: label, id: UUID()); undo = u; undoWork = f
        Task { try? await Task.sleep(for: .seconds(6)); if undo == u { undo = nil; undoWork = nil } }
    }
    func runUndo() { let f = undoWork; undo = nil; undoWork = nil; f?(); Haptic.tick() }

    func drink(_ d: DrinkDef, day: String? = nil, time: String? = nil) { addWater(d.ml, d.name, caf: d.caf, day: day, time: time) }
    func addWater(_ ml: Int, _ type: String, caf: Int = 0, day: String? = nil, time: String? = nil) {
        guard ml > 0 else { return }
        now = Date()
        let k = day ?? today, id = newID()
        change(k) { $0.water.append(Drop(id: id, amount: ml, type: type, time: time ?? nowTime, caf: caf)) }
        if k == today {
            WaterSim.shared.drank(); Haptic.pour(); hint = nil
            if caf > 0 {
                let left = Int(db.caffeine(at: bedtime, clock: clock).rounded())
                if left > Int(Caffeine.bedLimit) { hint = "Na spaní ti z kofeinu zbude asi \(left) mg" }
                else if db.day(k).caf > Caffeine.dayLimit { hint = "Dnes máš přes \(Caffeine.dayLimit) mg kofeinu" }
            }
            offerUndo("Vrátit \(ml) ml") { [weak self] in self?.removeWater(id, day: k, quiet: true) }
        }
    }
    func removeWater(_ id: MS, day k: String, quiet: Bool = false) {
        guard let it = db.day(k).water.first(where: { $0.id == id }) else { return }
        db.dead.insert(id); hint = nil
        change(k) { $0.water.removeAll { $0.id == id } }
        // vrácený záznam dostane nové id – starý už má v cloudu náhrobek
        if !quiet { offerUndo("Vrátit smazané") { [weak self] in guard let self else { return }; var x = it; x.id = self.newID(); self.change(k) { $0.water.append(x) } } }
    }
    func editWater(_ d: Drop, day k: String) { change(k) { if let i = $0.water.firstIndex(where: { $0.id == d.id }) { var x = d; x.edited = newID(); $0.water[i] = x } } }

    func setSlot(_ s: Slot, day k: String, _ st: SlotState, at: Date? = nil) {
        now = Date()
        switch s.state { case .taken(let id), .skipped(let id): db.dead.insert(id); default: break }
        change(k) { d in
            if case .taken(let old) = s.state { d.vit[s.supp.id]?.removeAll { $0 == old } }
            d.doses.removeAll { $0.supp == s.supp.id && $0.slot == s.index }
            switch st {
            case .open: break
            case .skipped: d.doses.append(Dose(id: newID(), supp: s.supp.id, slot: s.index, skip: true))
            case .taken:
                // minulý den: čas dávky z plánu, ne dnešní hodina
                let when = at ?? (k == today ? Date() : clock.date(k, toMins(s.time) ?? 720))
                var id = MS(when.timeIntervalSince1970 * 1000)
                while db.dead.contains(id) || d.doses.contains(where: { $0.id == id }) || (d.vit[s.supp.id] ?? []).contains(id) { id += 1 }
                d.doses.append(Dose(id: id, supp: s.supp.id, slot: s.index, skip: false)); d.vit[s.supp.id, default: []].append(id)
            }
        }
        if case .taken = st { Haptic.pop() } else { Haptic.tick() }
    }
    func take(ids: [String], day k: String, skip: Bool = false) {
        for id in ids { if let s = db.slots(k, clock: clock).first(where: { $0.id == id }), s.state == .open { setSlot(s, day: k, skip ? .skipped(0) : .taken(0)) } }
    }
    func slots(_ k: String) -> [Slot] { db.slots(k, clock: clock) }
    /// čeká = čas už přišel a nic se s dávkou nestalo
    func isDue(_ s: Slot) -> Bool { s.state == .open && clock.order(s.time) <= clock.order(clock.mins(now)) }

    func saveMeal(_ m: Meal, day k: String, photo: UIImage?) {
        var x = m; let isNew = m.id == 0
        if isNew { x.id = newID() } else { x.edited = newID() }
        if let photo { Photos.save(photo, x.id) }
        change(k) { d in if let i = d.food.firstIndex(where: { $0.id == x.id }) { d.food[i] = x } else { d.food.append(x) } }
        if isNew, k == today { offerUndo("Vrátit jídlo") { [weak self] in self?.removeMeal(x.id, day: k, quiet: true) } }
    }
    func removeMeal(_ id: MS, day k: String, quiet: Bool = false) {
        guard let it = db.day(k).food.first(where: { $0.id == id }) else { return }
        db.dead.insert(id)
        change(k) { $0.food.removeAll { $0.id == id } }
        if !quiet { offerUndo("Vrátit smazané") { [weak self] in guard let self else { return }; var x = it; x.id = self.newID(); Photos.move(id, x.id); self.change(k) { $0.food.append(x) } } }
    }
    func setPrefs(_ f: (inout Prefs) -> Void) {
        var p = db.prefs; f(&p); guard p != db.prefs else { return }
        // dny bez vlastního cíle a plánu (třeba z webu) si zapamatují ten dosavadní
        db.freeze(before: today)
        p.updatedAt = newID(); db.prefs = p
        if var d = db.days[today] { d.snap = Snap(at: newID(), goal: p.goal, plan: p.supps); db.days[today] = d; dirty.insert(today) }
        commit()
    }
    /// nejbližší čas spaní
    var bedtime: Date { clock.date(today, db.prefs.sleep % 1440) }
    func replaceAll(_ d: DB) { db = d }

    // MARK: - cloud (trackerrr-sync, stejný jako web)

    static let url = URL(string: "https://trackerrr-sync.jendovyapky.workers.dev/data")!
    static func cleanKey(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = t.range(of: "klic=") { t = String(t[r.upperBound...]) }
        t = t.filter { $0.isLetter || $0.isNumber }
        return t.range(of: "^[a-km-z2-9]{24}$", options: .regularExpression) != nil ? t : nil
    }
    private func call(_ method: String, _ body: JSON? = nil) async throws -> JSON {
        var r = URLRequest(url: Self.url, timeoutInterval: 20); r.httpMethod = method
        r.setValue("Bearer \(cloudKey)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (d, res) = try await URLSession.shared.data(for: r)
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw NSError(domain: "cloud", code: code) }
        return (try JSONSerialization.jsonObject(with: d) as? JSON) ?? [:]
    }
    func syncNow(full: Bool = false) async {
        guard !cloudKey.isEmpty else { sync = .off; return }
        if syncing { again = true; return }
        syncing = true; sync = .busy
        let sent = dirty
        do {
            // prázdný cloud, do kterého už tenhle telefon ukládal = smazalo ho jiné zařízení → nenaplnit ho znovu
            if ud.bool(forKey: "synced") {
                let there = DB(try await call("GET"), prefs: db.prefs)
                if there.days.isEmpty, there.lastUpdated == 0 { throw NSError(domain: "cloud", code: 410) }
            }
            let got = DB(try await call("POST", db.json(only: full ? nil : sent)), prefs: db.prefs)
            if cloudKey.isEmpty { syncing = false; return } // mezitím odpojeno
            ud.set(true, forKey: "synced")
            db = DB.merge(db, got); dirty.subtract(sent); if full { dirty = [] }
            save(); reschedule(); sync = .ok; syncError = ""
        } catch let e as NSError {
            sync = .err
            if e.domain == "cloud", e.code == 410 { disconnect(); syncError = "Tenhle cloud byl smazaný z jiného zařízení. Data v telefonu zůstala." }
            else { syncError = "Cloud teď neodpovídá, data jsou v telefonu." }
        }
        syncing = false
        if again { again = false; await syncNow() }
    }
    func refresh() async { now = Date(); await syncNow(full: ud.object(forKey: "pulled") as? String != today); if sync == .ok { ud.set(today, forKey: "pulled") } }
    func connect(_ key: String?) async -> Bool {
        let k = key ?? String((0..<24).map { _ in "abcdefghijkmnpqrstuvwxyz23456789".randomElement()! })
        ud.set(false, forKey: "synced"); cloudKey = k; Keychain.set("cloud", k)
        // připojení k existujícímu cloudu: jeho suplementy, nápoje a cíl mají přednost před tím, co je v telefonu
        if key != nil { db.freeze(before: today); db.prefs.updatedAt = 0 }
        await syncNow(full: true)
        if sync != .ok { cloudKey = ""; Keychain.set("cloud", nil); return false }
        return true
    }
    func disconnect() { cloudKey = ""; Keychain.set("cloud", nil); sync = .off; upload?.cancel() }
    func deleteCloud() async -> Bool { do { _ = try await call("DELETE"); disconnect(); return true } catch { return false } }

    // MARK: - záloha

    func export() -> URL? {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("trackerrr-\(today).json")
        guard let d = try? JSONSerialization.data(withJSONObject: db.json(), options: .prettyPrinted), (try? d.write(to: u)) != nil else { return nil }
        return u
    }
    func importFile(_ u: URL) -> Int? {
        let s = u.startAccessingSecurityScopedResource(); defer { if s { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), var j = (try? JSONSerialization.jsonObject(with: d)) as? JSON, j.keys.contains(where: DB.isDay) else { return nil }
        // webová záloha má suplementy jen v _config
        if j["_settings"] == nil, let c = j["_config"] as? JSON { j["_settings"] = ["updatedAt": jnum(c["settingsUpdated"]) ?? 1, "waterGoal": c["waterGoal"] ?? 2100, "drinks": c["drinks"] ?? [Any](), "supps": c["customSuplementsList"] ?? [Any]()] as JSON }
        let got = DB(j, prefs: db.prefs)
        db = DB.merge(db, got); dirty.formUnion(got.days.keys); commit()
        return got.days.count
    }

    // MARK: - připomínky

    private var planTask: Task<Void, Never>?
    func reschedule() {
        planTask?.cancel()
        planTask = Task {
            try? await Task.sleep(for: .milliseconds(250)); if Task.isCancelled { return }
            await Reminders.apply(remindSupps || remindWater ? Planner.plan(db, now: Date(), clock: clock, supps: remindSupps, water: remindWater, every: every) : [], drinks: db.prefs.drinks)
        }
    }
}

enum Keychain {
    static func get(_ k: String) -> String? {
        var r: CFTypeRef?
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: k, kSecAttrService: "trackerrr", kSecReturnData: true]
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return UserDefaults.standard.string(forKey: "k_" + k) }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ k: String, _ v: String?) {
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: k, kSecAttrService: "trackerrr"]
        SecItemDelete(q as CFDictionary); UserDefaults.standard.removeObject(forKey: "k_" + k)
        guard let v else { return }
        var a = q; a[kSecValueData] = Data(v.utf8); a[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        // bez podpisu s klíčenkou (některé sideload profily) se klíč uloží aspoň do nastavení appky
        if SecItemAdd(a as CFDictionary, nil) != errSecSuccess { UserDefaults.standard.set(v, forKey: "k_" + k) }
    }
}

/// fotky jídel zůstávají jen v telefonu
enum Photos {
    static let dir: URL = { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Fotky"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }()
    private static let cache = NSCache<NSString, UIImage>()
    /// barevný náhled do seznamů
    static func thumb(_ id: MS) -> UIImage? {
        let k = "t\(id)" as NSString
        if let c = cache.object(forKey: k) { return c }
        guard id != 0, let i = UIImage(contentsOfFile: url(id).path), let t = i.preparingThumbnail(of: CGSize(width: 1000, height: 1000 * i.size.height / max(1, i.size.width))) else { return nil }
        cache.setObject(t, forKey: k); return t
    }
    static func url(_ id: MS) -> URL { dir.appendingPathComponent("\(id).jpg") }
    static func save(_ i: UIImage, _ id: MS) {
        let k = min(1, 1400 / max(i.size.width, i.size.height)), s = CGSize(width: i.size.width * k, height: i.size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let small = UIGraphicsImageRenderer(size: s, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: s)) }
        try? small.jpegData(compressionQuality: 0.85)?.write(to: url(id)); cache.removeObject(forKey: "\(id)" as NSString); cache.removeObject(forKey: "t\(id)" as NSString)
    }
    static func move(_ a: MS, _ b: MS) { try? FileManager.default.moveItem(at: url(a), to: url(b)) }
    /// fotka jako z termotiskárny účtenek (černobílé tečky)
    static func thermal(_ id: MS) -> UIImage? {
        if let c = cache.object(forKey: "\(id)" as NSString) { return c }
        guard let i = UIImage(contentsOfFile: url(id).path), let t = thermal(i) else { return nil }
        cache.setObject(t, forKey: "\(id)" as NSString); return t
    }
    static func thermal(_ img: UIImage, width W: Int = 260) -> UIImage? {
        let ratio = min(1, max(0.5, img.size.height / img.size.width)), H = Int(CGFloat(W) * ratio)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let crop = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: f).image { _ in
            let k = max(CGFloat(W) / img.size.width, CGFloat(H) / img.size.height), w = img.size.width * k, h = img.size.height * k
            img.draw(in: CGRect(x: (CGFloat(W) - w) / 2, y: (CGFloat(H) - h) / 2, width: w, height: h))
        }
        // paměť drží sám CGContext (ukazatel na pole Swiftu platí jen během volání → černá fotka)
        guard let cg = crop.cgImage, let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue), let mem = c.data else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        let buf = mem.bindMemory(to: UInt8.self, capacity: W * H)
        var px = [UInt8](UnsafeBufferPointer(start: buf, count: W * H))
        // roztáhnout kontrast, pak Floyd–Steinberg
        let sorted = px.sorted(), lo = Float(sorted[W * H / 50]), hi = Float(sorted[W * H * 49 / 50])
        var g = px.map { min(255, max(0, (Float($0) - lo) / max(1, hi - lo) * 235 + 18)) }
        for y in 0..<H { for x in 0..<W {
            let i = y * W + x, old = g[i], new: Float = old < 128 ? 0 : 255, e = old - new; px[i] = new == 0 ? 30 : 251
            if x + 1 < W { g[i + 1] += e * 7 / 16 }
            if y + 1 < H { if x > 0 { g[i + W - 1] += e * 3 / 16 }; g[i + W] += e * 5 / 16; if x + 1 < W { g[i + W + 1] += e / 16 } }
        } }
        for i in px.indices { buf[i] = px[i] }
        guard let o = c.makeImage() else { return nil }
        return UIImage(cgImage: o)
    }
}
