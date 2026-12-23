import Foundation

/* Jádro Trackerrru bez UI: data (stejný tvar jako webová appka a cloud), slučování, den, dávky, tempo, kofein.
   Jen Foundation, testuje se samostatně v CI (ios/Tests/main.swift). */

typealias MS = Int64
typealias JSON = [String: Any]

func jnum(_ v: Any?) -> Int64? {
    if let n = v as? NSNumber { return n.int64Value }
    if let s = v as? String, let d = Double(s) { return Int64(d) }
    return nil
}
func jint(_ v: Any?, _ def: Int = 0) -> Int { jnum(v).map { Int($0) } ?? def }
func jstr(_ v: Any?) -> String { (v as? String) ?? "" }

// MARK: - záznamy

struct Drop: Equatable, Identifiable {
    var id: MS, amount: Int, type: String, time: String
    var caf = 0            // mg kofeinu
    var edited: MS = 0
    init(id: MS, amount: Int, type: String, time: String, caf: Int = 0) { self.id = id; self.amount = amount; self.type = type; self.time = time; self.caf = caf }
    init?(_ j: Any) {
        guard let j = j as? JSON, let id = jnum(j["id"]) else { return nil }
        self.id = id; amount = jint(j["amount"]); type = jstr(j["type"]); time = jstr(j["time"]); edited = jnum(j["edited"]) ?? 0
        caf = j["caf"] != nil ? jint(j["caf"]) : Caffeine.guess(type, amount)
    }
    var json: JSON { ["id": id, "amount": amount, "type": type, "time": time, "caf": caf, "edited": edited] }
}

struct Meal: Equatable, Identifiable {
    var id: MS, category: String, place: String, detail: String, emoji: String, stars: Int, time: String
    var emojiManual = false
    var edited: MS = 0
    init(id: MS, category: String, place: String, detail: String, emoji: String, stars: Int, time: String) {
        self.id = id; self.category = category; self.place = place; self.detail = detail; self.emoji = emoji; self.stars = stars; self.time = time
    }
    init?(_ j: Any) {
        guard let j = j as? JSON, let id = jnum(j["id"]) else { return nil }
        self.id = id; category = jstr(j["category"]); emoji = jstr(j["emoji"]); stars = jint(j["stars"]); time = jstr(j["time"])
        emojiManual = (j["emojiManual"] as? Bool) ?? false; edited = jnum(j["edited"]) ?? 0
        if j["place"] != nil || j["detail"] != nil { place = jstr(j["place"]); detail = jstr(j["detail"]) } else {
            let n = jstr(j["name"]).components(separatedBy: " | ")
            place = n.first ?? ""; detail = n.dropFirst().joined(separator: " | ")
        }
    }
    var title: String { detail.isEmpty ? place : detail }
    var json: JSON {
        ["id": id, "category": category, "place": place, "detail": detail, "emoji": emoji, "stars": stars, "time": time, "emojiManual": emojiManual, "edited": edited,
         "name": detail.isEmpty ? place : (place.isEmpty ? detail : "\(place) | \(detail)")]
    }
}

/// vzatá nebo vynechaná dávka s konkrétním místem v plánu (web zná jen počet → vynechaná ranní se pletla s odpolední)
struct Dose: Equatable {
    var id: MS, supp: String, slot: Int, skip: Bool
    init(id: MS, supp: String, slot: Int, skip: Bool) { self.id = id; self.supp = supp; self.slot = slot; self.skip = skip }
    init?(_ j: Any) {
        guard let j = j as? JSON, let id = jnum(j["id"]) else { return nil }
        self.id = id; supp = jstr(j["s"]); slot = jint(j["slot"]); skip = (j["skip"] as? Bool) ?? false
    }
    var json: JSON { ["id": id, "s": supp, "slot": slot, "skip": skip] }
}

struct Supp: Equatable, Identifiable {
    var id: String, name: String, times: [String], cap: Int
    init(id: String, name: String, times: [String], cap: Int = 0) { self.id = id; self.name = name; self.times = times; self.cap = cap }
    init?(_ j: Any, index: Int = 0) {
        guard let j = j as? JSON else { return nil }
        id = jstr(j["id"]); name = jstr(j["name"]); cap = j["cap"] != nil ? jint(j["cap"]) : index % 6
        let t = (j["customTimes"] as? [String]) ?? []
        times = t.isEmpty ? Supp.defaults(max(1, jint(j["frequency"], 1))) : t
        if id.isEmpty || name.isEmpty { return nil }
    }
    static func defaults(_ n: Int) -> [String] {
        switch n {
        case 1: return ["13:00"]
        case 2: return ["09:00", "21:00"]
        case 3: return ["09:00", "15:00", "21:00"]
        case 4: return ["09:00", "13:00", "17:00", "21:00"]
        default: return (0..<n).map { hhmm(9 * 60 + $0 * (12 * 60) / (n - 1)) }
        }
    }
    var json: JSON { ["id": id, "name": name, "frequency": times.count, "customTimes": times, "desc": times.joined(separator: " · "), "cap": cap] }
}

struct DrinkDef: Equatable, Identifiable {
    var id: String, name: String, ml: Int, icon: String, caf: Int
    init(id: String, name: String, ml: Int, icon: String, caf: Int = 0) { self.id = id; self.name = name; self.ml = ml; self.icon = icon; self.caf = caf }
    init?(_ j: Any) {
        guard let j = j as? JSON else { return nil }
        id = jstr(j["id"]); name = jstr(j["name"]); ml = jint(j["ml"]); icon = jstr(j["icon"])
        caf = j["caf"] != nil ? jint(j["caf"]) : Caffeine.guess(name, ml)
        if ml <= 0 { return nil }
    }
    var json: JSON { ["id": id, "name": name, "ml": ml, "icon": icon, "caf": caf] }
}

/// cíl a plán platné v ten den – změna nastavení tak nepřepíše historii ani sérii
struct Snap: Equatable {
    var at: MS, goal: Int, plan: [Supp]
    init(at: MS, goal: Int, plan: [Supp]) { self.at = at; self.goal = goal; self.plan = plan }
    init?(_ j: Any?) {
        guard let j = j as? JSON, let a = jnum(j["at"]) else { return nil }
        at = a; goal = jint(j["goal"], 2100); plan = ((j["plan"] as? [Any]) ?? []).compactMap { Supp($0) }
    }
    var json: JSON { ["at": at, "goal": goal, "plan": plan.map(\.json)] }
}

struct Day: Equatable {
    var water: [Drop] = [], food: [Meal] = [], vit: [String: [MS]] = [:], doses: [Dose] = [], snap: Snap?
    init() {}
    init(_ j: JSON) {
        water = ((j["waterLogs"] as? [Any]) ?? []).compactMap { Drop($0) }
        food = ((j["food"] as? [Any]) ?? []).compactMap { Meal($0) }
        doses = ((j["doses"] as? [Any]) ?? []).compactMap { Dose($0) }
        for (k, v) in (j["vitamins"] as? JSON) ?? [:] { let a = ((v as? [Any]) ?? []).compactMap { jnum($0) }; if !a.isEmpty { vit[k] = a } }
        snap = Snap(j["snap"])
    }
    var ml: Int { water.reduce(0) { $0 + $1.amount } }
    var caf: Int { water.reduce(0) { $0 + $1.caf } }
    var isEmpty: Bool { water.isEmpty && food.isEmpty && doses.isEmpty && vit.values.allSatisfy(\.isEmpty) }
    var json: JSON {
        var o: JSON = ["water": ml, "waterLogs": water.map(\.json), "food": food.map(\.json), "vitamins": vit, "doses": doses.map(\.json)]
        if let snap { o["snap"] = snap.json }
        return o
    }
    func stars() -> Double? { let r = food.filter { $0.stars > 0 }; return r.isEmpty ? nil : Double(r.reduce(0) { $0 + $1.stars }) / Double(r.count) }
}

struct Prefs: Equatable {
    var updatedAt: MS = 0
    var goal = 2100
    var drinks: [DrinkDef] = [DrinkDef(id: "glass", name: "Voda", ml: 250, icon: "glass"), DrinkDef(id: "monster", name: "Monster", ml: 500, icon: "can", caf: 160), DrinkDef(id: "stanley", name: "Stanley", ml: 900, icon: "cup")]
    var supps: [Supp] = []
    var dayStart = 4 * 60, wake = 7 * 60, sleep = 23 * 60 // minuty dne
    init() {}
    init(_ j: JSON, base: Prefs = Prefs()) {
        self = base
        updatedAt = jnum(j["updatedAt"]) ?? 0
        if jint(j["waterGoal"]) > 0 { goal = jint(j["waterGoal"]) }
        if let d = j["drinks"] as? [Any], !d.isEmpty { drinks = d.compactMap { DrinkDef($0) } }
        if let s = j["supps"] as? [Any] { supps = s.enumerated().compactMap { Supp($1, index: $0) } }
        if j["dayStart"] != nil { dayStart = jint(j["dayStart"]) }
        if j["wake"] != nil { wake = jint(j["wake"]) }
        if j["sleep"] != nil { sleep = jint(j["sleep"]) }
    }
    var json: JSON { ["updatedAt": updatedAt, "waterGoal": goal, "drinks": drinks.map(\.json), "supps": supps.map(\.json), "places": [Any](), "dayStart": dayStart, "wake": wake, "sleep": sleep] }
}

// MARK: - čas

func toMins(_ t: String) -> Int? {
    let p = t.split(separator: ":"); guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
    return h * 60 + m
}
func hhmm(_ m: Int) -> String { let x = ((m % 1440) + 1440) % 1440; return String(format: "%02d:%02d", x / 60, x % 60) }

/// den, který začíná podle nastavení (třeba ve 4:00): pití po půlnoci patří ještě ke včerejšku
struct DayClock {
    var cal: Calendar
    var start: Int
    init(start: Int, cal: Calendar = .current) { var c = Calendar(identifier: .gregorian); c.timeZone = cal.timeZone; self.cal = c; self.start = start }
    func mins(_ d: Date) -> Int { let c = cal.dateComponents([.hour, .minute], from: d); return (c.hour ?? 0) * 60 + (c.minute ?? 0) }
    func key(_ d: Date) -> String {
        let base = mins(d) < start ? cal.date(byAdding: .day, value: -1, to: d)! : d
        return fmt(base)
    }
    func fmt(_ d: Date) -> String { let c = cal.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    /// poledne kalendářního dne (bezpečné přes změnu času)
    func noon(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: p.first ?? 2026, month: p.count > 1 ? p[1] : 1, day: p.count > 2 ? p[2] : 1, hour: 12)) ?? Date()
    }
    func add(_ key: String, _ n: Int) -> String { fmt(cal.date(byAdding: .day, value: n, to: noon(key))!) }
    /// pořadí v rámci dne: 0 = začátek dne, 00:30 je tak až po 23:00
    func order(_ m: Int) -> Int { ((m - start) % 1440 + 1440) % 1440 }
    func order(_ t: String) -> Int { order(toMins(t) ?? start) }
    /// skutečný okamžik času v daném dni
    func date(_ key: String, _ m: Int) -> Date {
        let day = m < start ? add(key, 1) : key, n = noon(day)
        return cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: n) ?? n
    }
    func monday(_ key: String) -> String { add(key, -((cal.component(.weekday, from: noon(key)) + 5) % 7)) }
}

// MARK: - kofein

enum Caffeine {
    static let halfLife = 5.0, bedLimit = 50.0, dayLimit = 400
    static func guess(_ name: String, _ ml: Int) -> Int {
        let n = Emoji.fold(name)
        if n.contains("monster") || n.contains("red bull") || n.contains("redbull") || n.contains("energ") { return ml * 32 / 100 }
        if n.contains("espres") || n.contains("kafe") || n.contains("kava") || n.contains("coffee") || n.contains("latte") || n.contains("cappu") { return 90 }
        if n.contains("cola") || n.contains("kola") || n.contains("pepsi") { return ml * 10 / 100 }
        if n.contains("caj") || n.contains("matcha") { return 40 }
        return 0
    }
    static func left(_ doses: [(Date, Int)], at t: Date) -> Double {
        doses.reduce(0) { s, d in let h = t.timeIntervalSince(d.0) / 3600; return h < 0 ? s : s + Double(d.1) * pow(0.5, h / halfLife) }
    }
}

// MARK: - databáze

enum SlotState: Equatable { case open, taken(MS), skipped(MS) }
struct Slot: Equatable, Identifiable { var supp: Supp, index: Int, state: SlotState; var id: String { "\(supp.id)#\(index)" }; var time: String { supp.times[index] } }

struct DB: Equatable {
    var days: [String: Day] = [:]
    var dead: Set<MS> = []
    var prefs = Prefs()
    var lastUpdated: MS = 0

    static func isDay(_ k: String) -> Bool { k.count == 10 && k.split(separator: "-").count == 3 && k.allSatisfy { $0.isNumber || $0 == "-" } }

    init() {}
    init(_ j: JSON, prefs base: Prefs = Prefs()) {
        lastUpdated = jnum(j["lastUpdated"]) ?? 0
        dead = Set(((j["deletedLogs"] as? [Any]) ?? []).compactMap { jnum($0) })
        for (k, v) in j where DB.isDay(k) { if let d = v as? JSON { days[k] = Day(d) } }
        if let s = j["_settings"] as? JSON { prefs = Prefs(s, base: base) } else { prefs = base; prefs.updatedAt = 0 }
    }
    /// only = pošli jen tyhle dny (jinak by se s každým ťuknutím posílala celá historie)
    func json(only: Set<String>? = nil) -> JSON {
        var o: JSON = ["lastUpdated": lastUpdated, "deletedLogs": Array(dead).sorted(), "_settings": prefs.json]
        for (k, d) in days where only == nil || only!.contains(k) { o[k] = d.json }
        return o
    }

    static func merge(_ a: DB, _ b: DB) -> DB {
        var o = DB()
        o.dead = a.dead.union(b.dead); o.lastUpdated = max(a.lastUpdated, b.lastUpdated)
        o.prefs = a.prefs.updatedAt >= b.prefs.updatedAt ? a.prefs : b.prefs
        for k in Set(a.days.keys).union(b.days.keys) {
            let x = a.days[k] ?? Day(), y = b.days[k] ?? Day()
            var d = Day()
            d.water = pick(x.water, y.water, o.dead, { $0.id }, { $0.edited })
            d.food = pick(x.food, y.food, o.dead, { $0.id }, { $0.edited })
            d.doses = pick(x.doses, y.doses, o.dead, { $0.id }, { _ in 0 })
            for v in Set(x.vit.keys).union(y.vit.keys) {
                let s = Set(x.vit[v] ?? []).union(y.vit[v] ?? []).subtracting(o.dead)
                if !s.isEmpty { d.vit[v] = s.sorted() }
            }
            d.snap = (x.snap?.at ?? 0) >= (y.snap?.at ?? 0) ? (x.snap ?? y.snap) : y.snap
            if !d.isEmpty { o.days[k] = d }
        }
        return o
    }
    private static func pick<T>(_ a: [T], _ b: [T], _ dead: Set<MS>, _ id: (T) -> MS, _ ed: (T) -> MS) -> [T] {
        var m: [MS: T] = [:]
        for i in a + b where !dead.contains(id(i)) { if let p = m[id(i)], ed(p) >= ed(i) { continue }; m[id(i)] = i }
        return m.values.sorted { id($0) < id($1) }
    }

    mutating func freeze(before today: String) {
        for (k, d) in days where k < today && d.snap == nil { days[k]!.snap = Snap(at: 1, goal: prefs.goal, plan: prefs.supps) }
    }

    // MARK: čtení
    func day(_ k: String) -> Day { days[k] ?? Day() }
    func goal(_ k: String) -> Int { days[k]?.snap?.goal ?? prefs.goal }
    func plan(_ k: String) -> [Supp] { days[k]?.snap?.plan ?? prefs.supps }

    /// stav každé naplánované dávky; staré záznamy z webu (jen časy) se přiřadí k nejbližšímu volnému místu
    func slots(_ k: String, clock: DayClock) -> [Slot] {
        let d = day(k); var out: [Slot] = []
        for s in plan(k) {
            var st = [SlotState](repeating: .open, count: s.times.count)
            for x in d.doses where x.supp == s.id && st.indices.contains(x.slot) { st[x.slot] = x.skip ? .skipped(x.id) : .taken(x.id) }
            let known = Set(d.doses.map(\.id))
            for t in (d.vit[s.id] ?? []).sorted() where !known.contains(t) {
                let m = clock.order(clock.mins(Date(timeIntervalSince1970: Double(t) / 1000)))
                let free = st.indices.filter { st[$0] == .open }
                if let i = free.min(by: { abs(clock.order(s.times[$0]) - m) < abs(clock.order(s.times[$1]) - m) }) { st[i] = .taken(t) }
            }
            for i in st.indices { out.append(Slot(supp: s, index: i, state: st[i])) }
        }
        return out.sorted { (clock.order($0.time), $0.supp.name) < (clock.order($1.time), $1.supp.name) }
    }

    /// kolik bys měl mít vypito: od vstávání do 2 h před spaním
    func pace(_ now: Date, clock: DayClock) -> Int {
        let a = clock.order(prefs.wake), b = max(a + 60, clock.order(prefs.sleep) - 120), x = clock.order(clock.mins(now))
        return Int((Double(goal(clock.key(now))) * min(1, max(0, Double(x - a) / Double(b - a)))).rounded())
    }

    func streak(_ today: String, clock: DayClock) -> Int {
        var k = day(today).ml >= goal(today) ? today : clock.add(today, -1), n = 0
        while let d = days[k], d.ml > 0, d.ml >= goal(k) { n += 1; k = clock.add(k, -1) }
        return n
    }

    func caffeine(at t: Date, clock: DayClock) -> Double {
        let k = clock.key(t); var a: [(Date, Int)] = []
        for x in [clock.add(k, -1), k] { for w in day(x).water where w.caf > 0 { a.append((clock.date(x, toMins(w.time) ?? 720), w.caf)) } }
        return Caffeine.left(a, at: t)
    }

    struct Place: Identifiable, Equatable { var name: String, n: Int, avg: Double?, last: String, emoji: String; var id: String { name.lowercased() } }
    func places() -> [Place] {
        var m: [String: (String, Int, Int, Int, String, String)] = [:]
        for (k, d) in days { for f in d.food where !f.place.trimmingCharacters(in: .whitespaces).isEmpty {
            let key = f.place.lowercased(); var o = m[key] ?? (f.place, 0, 0, 0, "", "")
            o.1 += 1; if f.stars > 0 { o.2 += f.stars; o.3 += 1 }
            if k >= o.4 { o.4 = k; o.5 = f.emoji }
            m[key] = o
        } }
        return m.values.map { Place(name: $0.0, n: $0.1, avg: $0.3 > 0 ? Double($0.2) / Double($0.3) : nil, last: $0.4, emoji: $0.5) }
    }
}

// MARK: - připomínky (plánuje je přímo iPhone, bez serveru)

struct Reminder: Equatable {
    enum Kind: String { case supp, water, week }
    var id: String, date: Date, title: String, body: String, kind: Kind
    var day = "", slots: [String] = []
}

enum Planner {
    static func ml(_ v: Int) -> String { v >= 1000 ? String(format: "%.1f l", Double(v) / 1000).replacingOccurrences(of: ".", with: ",") : "\(v) ml" }
    static func join(_ a: [String]) -> String { a.count < 2 ? (a.first ?? "") : a.dropLast().joined(separator: ", ") + " a " + a.last! }

    static func plan(_ db: DB, now: Date, clock: DayClock, supps: Bool, water: Bool, every: Int, days: Int = 3) -> [Reminder] {
        var out: [Reminder] = []
        let today = clock.key(now)
        for n in 0..<days {
            let k = clock.add(today, n)
            if supps {
                let open = db.slots(k, clock: clock).filter { $0.state == .open }
                for (t, g) in Dictionary(grouping: open, by: \.time) {
                    guard let m = toMins(t) else { continue }
                    var seen: [String] = []; for s in g where !seen.contains(s.supp.name) { seen.append(s.supp.name) }
                    let at = clock.date(k, m)
                    for (j, d) in [at, at.addingTimeInterval(3600)].enumerated() where d > now {
                        out.append(Reminder(id: "supp-\(k)-\(t)-\(j)", date: d, title: join(seen), body: j == 0 ? "Je \(t), čas na dávku." : "Čeká už hodinu.", kind: .supp, day: k, slots: g.map(\.id)))
                    }
                }
            }
            if water {
                // když se už nenapiješ: v kolik budeš pozadu a o kolik
                let have = db.day(k).ml, goal = db.goal(k), a = clock.order(db.prefs.wake), b = clock.order(db.prefs.sleep)
                var left = n == 0 ? 8 : 3
                var o = n == 0 ? max(a + every, clock.order(clock.mins(now)) + every) : a + every
                while o <= b - 30, left > 0 {
                    let d = clock.date(k, (o + clock.start) % 1440)
                    let end = max(a + 60, b - 120), p = Int(Double(goal) * min(1, Double(o - a) / Double(end - a)))
                    if p - have >= 250, d > now { out.append(Reminder(id: "water-\(k)-\(o)", date: d, title: "Chybí ti \(ml(min(p, goal) - have))", body: "Máš \(ml(have)) z \(ml(goal)).", kind: .water, day: k)); left -= 1 }
                    o += every
                }
            }
        }
        // týdenní účtenka v neděli v 19:00
        let sun = clock.date(clock.add(clock.monday(today), 6), 19 * 60)
        for d in [sun, sun.addingTimeInterval(7 * 86400)] where d > now { out.append(Reminder(id: "week-\(clock.fmt(d))", date: d, title: "Týdenní účtenka", body: "Kolik jsi vypil, co jsi vynechal a co ti chutnalo nejvíc.", kind: .week)) }
        return Array(out.sorted { $0.date < $1.date }.prefix(60)) // iOS drží nejvýš 64
    }
}

// MARK: - ikonka jídla podle názvu

enum Emoji {
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ")).lowercased() }
    static let map: [([String], String)] = [
        (["baget"], "🥖"), (["sendvic", "toust", "toast", "panini"], "🥪"), (["burger", "big mac", "bigmac", "mcchick", "whopper"], "🍔"), (["pizz"], "🍕"),
        (["hot dog", "hotdog", "parek", "parky", "klobas"], "🌭"), (["burrit", "wrap", "tortil", "quesad"], "🌯"), (["kebab", "gyros", "durum", "falaf"], "🥙"), (["taco", "nacho"], "🌮"),
        (["sushi", "maki", "nigiri", "poke"], "🍣"), (["krevet"], "🍤"), (["gyoz", "dumpl", "pirozk", "pelmen"], "🥟"), (["ramen", "nudl", "udon", "pad thai", "pho "], "🍜"),
        (["spaget", "testovin", "pasta", "lasagn", "carbon", "penne", "gnocc"], "🍝"), (["curry", "tikka", "na kari"], "🍛"), (["rizot", "ryze"], "🍚"), (["polevk", "vyvar", "bujon"], "🍲"),
        (["gulas", "svickov", "omack", "segedin", "knedlo"], "🥘"), (["salat", "bowl"], "🥗"), (["jogurt", "musli", "kase", "ovesn", "granol"], "🥣"), (["palacin", "livan"], "🥞"), (["vafl"], "🧇"),
        (["hranol"], "🍟"), (["brambor"], "🥔"), (["rizek", "kure", "kurat", "nugget", "kridel"], "🍗"), (["losos", "ryba", "tunak", "kapr"], "🐟"), (["steak", "hovez", "vepr", "maso", "zebir"], "🥩"),
        (["slanin"], "🥓"), (["smazak", "hermelin", "smazeny syr", "syr "], "🧀"), (["vajic", "vejce", "omelet"], "🍳"), (["croiss", "rohlik", "housk"], "🥐"), (["chleb"], "🍞"),
        (["dort", "zakus", "cheesecake", "kolac", "buchta", "strudl", "brownie"], "🍰"), (["donut", "kobl"], "🍩"), (["susenk", "cookie"], "🍪"), (["cokolad"], "🍫"), (["zmrzl"], "🍦"),
        (["jablk", "ovoce"], "🍎"), (["banan"], "🍌"), (["avokad"], "🥑"), (["kafe", "kava", "latte", "espres"], "☕️"),
    ]
    static func guess(_ s: String) -> String? { let x = fold(s) + " "; return map.first { $0.0.contains { x.contains($0) } }?.1 }
}
