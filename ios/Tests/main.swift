import Foundation

// Testy jádra (CI: swiftc Core.swift main.swift). Každý odpovídá chybě z auditu webové appky.
var bad = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "✓ \(name)" : "✗ \(name)"); if !ok { bad += 1 } }

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Prague")!
let clock = DayClock(start: 240, cal: cal)
func at(_ d: String, _ t: String) -> Date { let p = d.split(separator: "-").map { Int($0)! }, m = toMins(t)!; return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: m / 60, minute: m % 60))! }
func ms(_ d: Date) -> MS { MS(d.timeIntervalSince1970 * 1000) }
let D = "2026-12-23"

// den začíná ve 4:00
check(clock.key(at("2026-12-24", "00:30")) == D, "0:30 patří ještě ke včerejšku")
check(clock.key(at("2026-12-24", "04:00")) == "2026-12-24", "ve 4:00 začíná nový den")
check(clock.order("00:30") > clock.order("23:00"), "0:30 je v pořadí až po 23:00")
check(clock.key(clock.date(D, 30)) == D, "okamžik po půlnoci se vrátí do správného dne")
check(clock.add("2026-03-28", 1) == "2026-03-29" && clock.add("2026-03-29", 1) == "2026-03-30", "změna času nepřeskočí den")
check(clock.monday(D) == "2026-12-21" && clock.monday("2026-12-27") == "2026-12-21", "týden začíná pondělím")

// dávky podle místa, ne podle počtu
var db = DB(); let multi = Supp(id: "m", name: "Multivitamin", times: ["09:00", "15:00"])
db.prefs.supps = [multi, Supp(id: "o", name: "Omega 3", times: ["13:00"])]
var d = Day(); d.doses = [Dose(id: 1, supp: "m", slot: 0, skip: true), Dose(id: 2, supp: "m", slot: 1, skip: false)]; d.vit = ["m": [2]]
db.days[D] = d
var s = db.slots(D, clock: clock).filter { $0.supp.id == "m" }
check(s[0].state == .skipped(1) && s[1].state == .taken(2), "vynechaná ranní a vzatá odpolední se nepletou")
d = Day(); d.vit = ["m": [ms(at(D, "15:20"))]]; db.days[D] = d
s = db.slots(D, clock: clock).filter { $0.supp.id == "m" }
check(s[0].state == .open && s[1].state != .open, "starý záznam z webu v 15:20 = odpolední dávka")

// Zpět po smazání: nové id přežije náhrobek ze serveru
var a = DB(), srv = DB(); a.days[D] = Day(); a.days[D]!.water = [Drop(id: 10, amount: 900, type: "Stanley", time: "09:00")]
srv = DB.merge(srv, a); a.days[D]!.water = []; a.dead = [10]; srv = DB.merge(srv, a); a = DB.merge(a, srv)
var back = a.days[D] ?? Day(); back.water = [Drop(id: 11, amount: 900, type: "Stanley", time: "09:00")]; a.days[D] = back
srv = DB.merge(srv, a); a = DB.merge(a, srv)
check(a.day(D).ml == 900, "vrácený záznam po synchronizaci zůstane")

// změna cíle nepřepíše minulost
var h = DB(); h.prefs.goal = 2100
for i in 1...3 { let k = clock.add(D, -i); var x = Day(); x.water = [Drop(id: MS(i), amount: 2100, type: "Voda", time: "10:00")]; x.snap = Snap(at: 1, goal: 2100, plan: []); h.days[k] = x }
h.prefs.goal = 3000
check(h.streak(D, clock: clock) == 3, "série přežije zvýšení cíle")

// tvar dat = web i cloud
let web: JSON = ["lastUpdated": 5, "deletedLogs": [7], "2026-12-20": ["water": 500, "waterLogs": [["id": 1766200000000, "amount": "500", "type": "Monster Energy", "time": "10:05"], ["id": 7, "amount": 1]], "food": [["id": 3, "category": "Oběd", "name": "Bageterie Boulevard | Kuřecí bageta", "emoji": "🥖", "stars": 4, "time": "12:30"]], "vitamins": ["m": [1766210000000]]],
    "_settings": ["updatedAt": 9, "waterGoal": 2400, "supps": [["id": "m", "name": "Multi", "frequency": 2, "customTimes": ["09:00", "15:00"]]], "drinks": [["id": "x", "name": "Monster", "ml": 500, "icon": "can"]]]]
let w = DB.merge(DB(), DB(web)), wd = w.day("2026-12-20")
check(wd.ml == 500 && wd.caf == 160, "import z webu: text 500 → číslo, kofein Monsteru 160 mg, smazané se nevrátí")
check(wd.food[0].place == "Bageterie Boulevard" && wd.food[0].detail == "Kuřecí bageta", "import z webu: podnik a jídlo")
check(w.prefs.goal == 2400 && w.prefs.dayStart == 240 && w.prefs.drinks[0].caf == 160, "import nastavení z webu")
let round = try! JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: w.json())) as! JSON
check(DB(round) == w, "uložit a načíst dá totéž")
check(w.json(only: []).keys.filter { DB.isDay($0) }.isEmpty, "částečné odeslání neposílá historii")

var fz = w; fz.prefs.supps = multi.id == "m" ? [multi] : []; fz.freeze(before: D); fz.prefs.goal = 9000; fz.prefs.supps = []
check(fz.goal("2026-12-20") == 2400 && fz.plan("2026-12-20") == [multi], "den z webu si nechá starý cíl a plán")
var ph = DB(); ph.prefs.updatedAt = 99; ph.prefs.goal = 1000; ph.prefs.updatedAt = 0
check(DB.merge(ph, DB(web)).prefs.goal == 2400, "po připojení klíčem vyhrají nastavení z cloudu")

// tempo a kofein
var p = DB()
check(p.pace(at(D, "07:00"), clock: clock) == 0 && p.pace(at(D, "21:00"), clock: clock) == 2100 && p.pace(at(D, "14:00"), clock: clock) == 1050, "tempo od vstávání do 2 h před spaním")
check(p.pace(at("2026-12-24", "01:00"), clock: clock) == 2100, "po půlnoci tempo nespadne na nulu")
p.days[D] = Day(); p.days[D]!.water = [Drop(id: 1, amount: 500, type: "Monster", time: "14:00", caf: 160)]
check(abs(p.caffeine(at: at(D, "19:00"), clock: clock) - 80) < 0.5, "po 5 h zbývá půlka kofeinu")

// připomínky
var r = DB(); r.prefs.supps = db.prefs.supps
var pl = Planner.plan(r, now: at(D, "14:30"), clock: clock, supps: true, water: true, every: 120, days: 1)
check(pl.contains { $0.kind == .supp && $0.title == "Multivitamin" && $0.date == at(D, "15:00") }, "dávka se připomene v čase")
check(!pl.contains { $0.kind == .supp && $0.title == "Omega 3" }, "dávka, kterou čekáš přes hodinu, už neotravuje")
check(pl.first { $0.kind == .water }?.date == at(D, "16:30"), "pití poprvé za nastavený interval")
check(!pl.contains { $0.kind == .water && clock.mins($0.date) > 23 * 60 }, "po spaní ticho")
var rd = Day(); rd.water = [Drop(id: 1, amount: 2100, type: "Voda", time: "10:00")]; rd.doses = [Dose(id: 2, supp: "m", slot: 1, skip: true)]; r.days[D] = rd
pl = Planner.plan(r, now: at(D, "14:30"), clock: clock, supps: true, water: true, every: 60, days: 1)
check(pl.allSatisfy { $0.kind == .week }, "splněno a vynecháno = žádné připomínky")
check(Planner.plan(DB(), now: at(D, "05:00"), clock: clock, supps: true, water: true, every: 60, days: 9).count <= 60, "nejvýš 60 připomínek")

check(Emoji.guess("Kuřecí bageta") == "🥖" && Emoji.guess("Svíčková na smetaně") == "🥘" && Emoji.guess("Phoenix") == nil && Emoji.guess("Losos") == "🐟", "ikonky jídla")
print(bad == 0 ? "VŠE OK" : "CHYB: \(bad)"); exit(bad == 0 ? 0 : 1)
