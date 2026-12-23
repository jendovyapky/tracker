import CoreText
import SwiftUI
import UIKit

/* Barvy, písma, haptika. Paleta: Aegean / Linen / Scarlet ve tmě. Doto = velká čísla, Geist = slova, Geist Mono = účtenka a časy. */
enum C {
    static let bg = Color(hex: 0x050D18), bg2 = Color(hex: 0x0B1D33), panel = Color(hex: 0x12253D), panel2 = Color(hex: 0x081423)
    static let linen = Color(hex: 0xF5F0E8), ink = Color(hex: 0x142338), mute = Color(hex: 0xA9BACD)
    static let blue = Color(hex: 0x1A6FBF), sky = Color(hex: 0x4A9AE2), red = Color(hex: 0xD91A2A), hot = Color(hex: 0xEE3B48), paper = Color(hex: 0xFBF8F1)
    static let back = LinearGradient(colors: [bg, bg2], startPoint: .top, endPoint: .bottom)
    /// barvy kapslí (levá, pravá půlka)
    static let caps: [(Color, Color)] = [(red, linen), (Color(hex: 0xF1B04C), Color(hex: 0xD98A1C)), (linen, sky), (.white, Color(hex: 0xE3DCCF)), (Color(hex: 0x2B8A6B), linen), (Color(hex: 0x3A3F4A), hot)]
    static func cap(_ i: Int) -> (Color, Color) { caps[((i % caps.count) + caps.count) % caps.count] }
}
extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
}

enum F {
    private static var desc: [String: CTFontDescriptor] = [:]
    /// písma jsou v balíčku ve složce Fonts; bere se přímo popis ze souboru, takže nezáleží na jménech řezů
    static func register() {
        for n in ["geist400", "geist500", "geist600", "mono400", "mono500", "doto900"] {
            guard let u = Bundle.main.url(forResource: n, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)
            if let d = (CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor])?.first { desc[n] = d }
        }
    }
    private static func f(_ n: String, _ s: CGFloat, _ w: Font.Weight) -> Font {
        guard let d = desc[n] else { return .system(size: s, weight: w) }
        return Font(CTFontCreateWithFontDescriptor(d, s, nil))
    }
    static func ui(_ s: CGFloat, _ w: Int = 400) -> Font { f("geist\(w)", s, w >= 600 ? .semibold : w >= 500 ? .medium : .regular) }
    static func mono(_ s: CGFloat, _ w: Int = 400) -> Font { f("mono\(w)", s, w >= 500 ? .medium : .regular) }
    static func dot(_ s: CGFloat) -> Font { f("doto900", s, .black) }
}

enum Haptic {
    private static let soft = UIImpactFeedbackGenerator(style: .soft), rigid = UIImpactFeedbackGenerator(style: .rigid), sel = UISelectionFeedbackGenerator(), note = UINotificationFeedbackGenerator()
    static func tick() { sel.selectionChanged() }
    static func pour() { soft.impactOccurred(intensity: 1) }
    static func pop() { rigid.impactOccurred() }
    static func ok() { note.notificationOccurred(.success) }
}

/// tlačítko se při stisku lehce zmenší
struct Press: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1).animation(.spring(duration: 0.22, bounce: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// Liquid Glass na iOS 26+, jinak průsvitný materiál
    @ViewBuilder func glass(_ r: CGFloat = 22, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(tint == nil ? .regular.interactive() : .regular.tint(tint!).interactive(), in: .rect(cornerRadius: r))
        } else {
            self.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: RoundedRectangle(cornerRadius: r, style: .continuous))
        }
    }
}

struct DrinkIcon: View {
    let name: String
    static let all = ["glass", "cup", "bottle", "can", "coffee", "drop"]
    private var sf: String {
        switch name { case "cup": return "takeoutbag.and.cup.and.straw.fill"; case "bottle": return "waterbottle.fill"; case "can": return "bolt.fill"; case "coffee": return "cup.and.saucer.fill"; case "drop": return "drop.fill"; default: return "mug.fill" }
    }
    var body: some View { Image(systemName: sf) }
}

extension View {
    /// obsah pod dolní lištou se ztmaví do ztracena
    func bottomFade() -> some View {
        overlay {
            VStack(spacing: 0) { Color.clear
            LinearGradient(stops: [.init(color: C.bg.opacity(0), location: 0), .init(color: C.bg.opacity(0.75), location: 0.45), .init(color: C.bg, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 160) }
            .ignoresSafeArea().allowsHitTesting(false)
        }
    }
}

func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String { n == 1 ? one : (2...4).contains(n) ? few : many }
func dec(_ v: Double, _ p: Int = 1) -> String { String(format: "%.\(p)f", v).replacingOccurrences(of: ".", with: ",") }
