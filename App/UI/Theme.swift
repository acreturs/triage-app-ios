import SwiftUI
import UIKit

/// Gestaltungsgrundlagen der App: Farben, Abstände, Schrift, Knopf-Stile.
/// Leitlinien: große Ziele (Handschuhe), hoher Kontrast (Sonne/Nacht), Farbe nie allein (immer Text + Symbol).
enum Theme {

    // MARK: Maße

    /// Mindesthöhe für Hauptaktionen (Vorgabe: ≥ 60 pt).
    static let hauptZiel: CGFloat = 64
    /// Mindesthöhe für Nebenaktionen (Apple-Minimum 44 pt, hier großzügiger).
    static let nebenZiel: CGFloat = 52
    static let ecke: CGFloat = 18
    static let eckeKlein: CGFloat = 12

    enum Abstand {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    // MARK: Neutrale Farben (folgen Hell/Dunkel automatisch)

    static let grund = Color(uiColor: .systemBackground)
    static let flaeche = Color(uiColor: .secondarySystemBackground)
    static let flaecheTief = Color(uiColor: .tertiarySystemBackground)
    static let linie = Color(uiColor: .separator)
    static let tinte = Color(uiColor: .label)
    static let gedaempft = Color(uiColor: .secondaryLabel)

    // MARK: Kategoriefarben
    // Kontrast Fläche ↔ Schrift jeweils ≥ 4.5:1 (WCAG AA), in beiden Erscheinungsbildern gleich,
    // damit ROT nachts dieselbe Farbe ist wie mittags.

    /// Weiß auf #C81E1E ≈ 5.9:1
    static let rot = Color(hex: 0xC81E1E)
    /// Schwarz auf #FFD60A ≈ 14:1
    static let gelb = Color(hex: 0xFFD60A)
    /// Weiß auf #1B7F3A ≈ 5.2:1
    static let gruen = Color(hex: 0x1B7F3A)
    /// Weiß auf #111111 ≈ 18:1 – im Dunkelmodus zusätzlich weißer Rand (siehe `KategorieRand`).
    static let schwarz = Color(hex: 0x111111)

    /// Aufnahme-Rot des großen Knopfes (unabhängig von der Kategorie ROT gedacht, aber gleiche Farbe: vertraut).
    static let aufnahme = Color(hex: 0xD32F2F)

    // MARK: Schrift

    /// Riesige Kategorie-Schrift („ROT“). Skaliert über `@ScaledMetric` in den Komponenten.
    static func kategorieSchrift(_ groesse: CGFloat) -> Font {
        .system(size: groesse, weight: .heavy, design: .rounded)
    }

    static let titel = Font.system(.title2, design: .rounded, weight: .bold)
    static let frage = Font.system(.title2, design: .default, weight: .semibold)
    static let knopf = Font.system(.title3, design: .rounded, weight: .bold)
    static let zahl = Font.system(.title, design: .rounded, weight: .heavy).monospacedDigit()
    static let klein = Font.system(.footnote, design: .default, weight: .medium)
}

extension Color {
    /// Farbe aus 0xRRGGBB.
    init(hex: UInt32, deckkraft: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: deckkraft
        )
    }
}

// MARK: - Knopf-Stile

/// Große, gefüllte Hauptaktion (z. B. „+ Patient“, „Nächster Patient“).
struct HauptKnopfStil: ButtonStyle {
    var farbe: Color = Theme.tinte
    var schrift: Color = Theme.grund
    var minHoehe: CGFloat = Theme.hauptZiel
    @Environment(\.isEnabled) private var aktiv

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.knopf)
            .multilineTextAlignment(.center)
            .foregroundStyle(schrift)
            .padding(.horizontal, Theme.Abstand.l)
            .frame(maxWidth: .infinity, minHeight: minHoehe)
            .background(farbe, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
            .opacity(aktiv ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
    }
}

/// Große Nebenaktion mit Rahmen (z. B. „Fertig“).
struct RahmenKnopfStil: ButtonStyle {
    var minHoehe: CGFloat = Theme.hauptZiel
    @Environment(\.isEnabled) private var aktiv

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.knopf)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.tinte)
            .padding(.horizontal, Theme.Abstand.m)
            .frame(maxWidth: .infinity, minHeight: minHoehe)
            .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                    .strokeBorder(Theme.tinte, lineWidth: 2)
            )
            .opacity(aktiv ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
    }
}

extension ButtonStyle where Self == HauptKnopfStil {
    static var haupt: HauptKnopfStil { HauptKnopfStil() }
}

extension ButtonStyle where Self == RahmenKnopfStil {
    static var rahmen: RahmenKnopfStil { RahmenKnopfStil() }
}

// MARK: - Bausteine

/// Karte mit ruhigem Hintergrund – Standardbehälter für Abschnitte.
struct Karte<Inhalt: View>: View {
    var polster: CGFloat = Theme.Abstand.m
    @ViewBuilder var inhalt: Inhalt

    var body: some View {
        inhalt
            .padding(polster)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
    }
}

/// Diagonale Streifen – kennzeichnet „vorläufig“ zusätzlich zur Blässe und zum Text.
struct Streifen: View {
    var farbe: Color
    var breite: CGFloat = 11

    var body: some View {
        Canvas { kontext, groesse in
            let schritt = breite * 2
            var x = -groesse.height
            while x < groesse.width {
                var pfad = Path()
                pfad.move(to: CGPoint(x: x, y: groesse.height))
                pfad.addLine(to: CGPoint(x: x + groesse.height, y: 0))
                pfad.addLine(to: CGPoint(x: x + groesse.height + breite, y: 0))
                pfad.addLine(to: CGPoint(x: x + breite, y: groesse.height))
                pfad.closeSubpath()
                kontext.fill(pfad, with: .color(farbe))
                x += schritt
            }
        }
        .accessibilityHidden(true)
    }
}
