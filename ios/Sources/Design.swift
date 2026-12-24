import CoreText
import SwiftUI
import UIKit

/* Vzhled: černá, systémové písmo (čísla SF Rounded), jedna akcentní modrá. Barvu navíc smí mít jen věc sama: kapsle, hvězdy, kofein.
   Geist Mono je jen na účtence. */
enum C {
    static let card = Color(hex: 0x1C1C1E), card2 = Color(hex: 0x2C2C2E), ink = Color(hex: 0x151515), paper = Color(hex: 0xFBF8F1)
    static let blue = Color(hex: 0x2F9BFF), deep = Color(hex: 0x0F62E6), caf = Color(hex: 0xC98A56), star = Color(hex: 0xFFC933), now = Color(hex: 0xFF9F0A)
    static let water = LinearGradient(colors: [Color(hex: 0x5CC0FF), Color(hex: 0x1273F2)], startPoint: .top, endPoint: .bottom)
    /// barvy kapslí (levá, pravá půlka)
    static let caps: [(Color, Color)] = [(Color(hex: 0xE5303D), Color(hex: 0xF4EFE6)), (Color(hex: 0xFFC25C), Color(hex: 0xF08E1E)), (Color(hex: 0xF4EFE6), Color(hex: 0x4AA3F0)),
                                         (.white, Color(hex: 0xDAD6CE)), (Color(hex: 0x2FA57E), Color(hex: 0xF4EFE6)), (Color(hex: 0x4A4F5C), Color(hex: 0xEE3B48))]
    static func cap(_ i: Int) -> (Color, Color) { caps[((i % caps.count) + caps.count) % caps.count] }
}
extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
}

enum F {
    private static var desc: [String: CTFontDescriptor] = [:]
    /// Geist Mono je v balíčku ve složce Fonts; bere se přímo popis ze souboru, takže nezáleží na jménech řezů
    static func register() {
        for n in ["mono400", "mono500"] {
            guard let u = Bundle.main.url(forResource: n, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)
            if let d = (CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor])?.first { desc[n] = d }
        }
    }
    static func mono(_ s: CGFloat, _ w: Int = 400) -> Font {
        guard let d = desc["mono\(w)"] else { return .system(size: s, weight: w >= 500 ? .medium : .regular, design: .monospaced) }
        return Font(CTFontCreateWithFontDescriptor(d, s, nil))
    }
    static func num(_ s: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: s, weight: w, design: .rounded) }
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
        configuration.label.scaleEffect(configuration.isPressed ? scale : 1).opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.2), value: configuration.isPressed)
    }
}
/// hlavní tlačítko dole v okně
struct Big: ButtonStyle {
    var color: Color = C.deep, text: Color = .white
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(on ? text : Color.secondary).frame(maxWidth: .infinity).frame(height: 54).background(on ? color : C.card2, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// Liquid Glass na iOS 26+, jinak průsvitný materiál
    @ViewBuilder func glass(tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(tint == nil ? .regular.interactive() : .regular.tint(tint!).interactive(), in: .capsule)
        } else {
            self.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: Capsule())
        }
    }
    func card(_ r: CGFloat = 24) -> some View { background(C.card, in: RoundedRectangle(cornerRadius: r, style: .continuous)) }
}
/// tenká čára mezi řádky, odsazená za ikonu jako v iOS
struct Hair: View { var body: some View { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 0.5).padding(.leading, 68) } }

/// nadpis části obrazovky
struct Head<T: View>: View {
    let title: String
    let trailing: T
    init(_ title: String, @ViewBuilder trailing: () -> T) { self.title = title; self.trailing = trailing() }
    var body: some View {
        HStack { Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader); Spacer(); trailing }.frame(minHeight: 36).padding(.horizontal, 4)
    }
}
extension Head where T == EmptyView { init(_ title: String) { self.init(title) { EmptyView() } } }

/// barevné kolečko s ikonou v řádku
struct Badge<V: View>: View {
    let color: Color, content: V
    init(_ color: Color, @ViewBuilder _ content: () -> V) { self.color = color; self.content = content() }
    var body: some View { content.font(.system(size: 17, weight: .semibold)).foregroundStyle(color).frame(width: 40, height: 40).background(color.opacity(0.16), in: Circle()) }
}

struct DrinkIcon: View {
    let name: String
    static let all = ["glass", "cup", "bottle", "can", "coffee", "drop"]
    static func color(_ name: String, caf: Int) -> Color { caf > 0 || name == "coffee" ? C.caf : C.blue }
    private var sf: String {
        switch name {
        case "cup": return "takeoutbag.and.cup.and.straw.fill"
        case "bottle": return "waterbottle.fill"
        case "can": return "bolt.fill"
        case "coffee": return "cup.and.saucer.fill"
        case "drop": return "drop.fill"
        default: return "mug.fill"
        }
    }
    var body: some View { Image(systemName: sf) }
}

/// kapsle: dvě půlky, lesk, spoj a stín
struct Pill: View {
    let cap: Int
    var width: CGFloat = 34
    private var halves: LinearGradient {
        let c = C.cap(cap)
        return LinearGradient(stops: [.init(color: c.0, location: 0.5), .init(color: c.1, location: 0.5)], startPoint: .leading, endPoint: .trailing)
    }
    private static let shade = LinearGradient(stops: [.init(color: .white.opacity(0.35), location: 0), .init(color: .clear, location: 0.4), .init(color: .black.opacity(0.38), location: 1)], startPoint: .top, endPoint: .bottom)
    private static let shine = LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.25)], startPoint: .leading, endPoint: .trailing)
    var body: some View {
        let h = width * 0.46
        ZStack {
            Capsule().fill(halves)
            Capsule().fill(Self.shade)
            Rectangle().fill(.black.opacity(0.18)).frame(width: 1)
            Capsule().fill(Self.shine).frame(width: width * 0.62, height: h * 0.15).offset(y: -h * 0.24)
        }
        .frame(width: width, height: h).clipShape(Capsule()).shadow(color: .black.opacity(0.45), radius: 3, y: 2)
    }
}

struct Stars: View {
    let n: Int
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: size * 0.16) {
            ForEach(1...5, id: \.self) { i in Image(systemName: "star.fill").font(.system(size: size)).foregroundStyle(i <= n ? C.star : Color.white.opacity(0.16)) }
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(n) z 5")
    }
}

func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String { n == 1 ? one : (2...4).contains(n) ? few : many }
func dec(_ v: Double, _ p: Int = 1) -> String { String(format: "%.\(p)f", v).replacingOccurrences(of: ".", with: ",") }
/// 2100 → „2 100“ s úzkou mezerou
func num(_ v: Int) -> String {
    let s = String(abs(v)); var o = ""
    for (i, c) in s.enumerated() { if i > 0, (s.count - i) % 3 == 0 { o += "\u{202F}" }; o.append(c) }
    return (v < 0 ? "-" : "") + o
}
