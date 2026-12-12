import SwiftUI
import TriageCore

/// Die große Farbfläche mit der Sichtungskategorie.
/// - sicher: volle Farbe, riesiges Wort, Symbol.
/// - vorläufig: blass + gestreift + gestrichelter Rand + Plakette „VORLÄUFIG“ – dreifach gekennzeichnet,
///   damit niemand eine Annahme für ein Ergebnis hält (auch nicht bei Sonne oder mit Farbsehschwäche).
/// - leer: gestrichelter Rahmen mit Aufforderung.
struct KategorieFlaeche: View {
    enum Zustand: Equatable {
        case leer
        case vorlaeufig(Kategorie)
        case sicher(Kategorie, fall: String?, manuell: Bool)
    }

    var zustand: Zustand
    /// Kompakt = eine Zeile weniger (für Listen-Köpfe).
    var kompakt = false

    @ScaledMetric(relativeTo: .largeTitle) private var wortGroesse: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var symbolGroesse: CGFloat = 34
    @Environment(\.colorScheme) private var schema

    private var form: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous) }

    var body: some View {
        Group {
            switch zustand {
            case .leer:
                leer
            case .vorlaeufig(let k):
                vorlaeufig(k)
            case .sicher(let k, let fall, let manuell):
                sicher(k, fall: fall, manuell: manuell)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vorlesetext)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Zustände

    private var leer: some View {
        VStack(spacing: Theme.Abstand.xs) {
            Text("Noch keine Sichtung")
                .font(Theme.titel)
            if !kompakt {
                Text("Sprich oder tippe, was du am Patienten siehst.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.gedaempft)
            }
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Abstand.l)
        .frame(maxWidth: .infinity)
        .overlay(form.strokeBorder(Theme.gedaempft, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
    }

    private func vorlaeufig(_ k: Kategorie) -> some View {
        VStack(alignment: .leading, spacing: Theme.Abstand.xs) {
            HStack(alignment: .center, spacing: Theme.Abstand.m) {
                Image(systemName: k.symbol)
                    .font(.system(size: symbolGroesse * 0.8, weight: .bold))
                Text(k.titel)
                    .font(Theme.kategorieSchrift(wortGroesse * 0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: Theme.Abstand.s)
                Plakette(text: String(localized: "VORLÄUFIG"), hintergrund: Theme.tinte, schrift: Theme.grund)
            }
            if !kompakt {
                Text("Gefährlichste noch mögliche Kategorie – es fehlen Angaben.")
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.tinte)
        .padding(.horizontal, Theme.Abstand.l)
        .padding(.vertical, Theme.Abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Theme.grund
                k.farbe.opacity(0.22)
                Streifen(farbe: k.farbe.opacity(0.26))
            }
            .clipShape(form)
        }
        .overlay(form.strokeBorder(k == .schwarz ? Theme.tinte : k.farbe, style: StrokeStyle(lineWidth: 3, dash: [10, 6])))
    }

    private func sicher(_ k: Kategorie, fall: String?, manuell: Bool) -> some View {
        HStack(alignment: .center, spacing: Theme.Abstand.m) {
            Image(systemName: k.symbol)
                .font(.system(size: symbolGroesse, weight: .bold))
            VStack(alignment: .leading, spacing: 0) {
                Text(k.titel)
                    .font(Theme.kategorieSchrift(wortGroesse))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if !kompakt {
                    Text(k.untertitel)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Abstand.s)
            VStack(alignment: .trailing, spacing: Theme.Abstand.xs) {
                Plakette(
                    text: manuell ? String(localized: "VON HAND") : String(localized: "SICHER"),
                    symbol: manuell ? "hand.raised.fill" : "checkmark",
                    hintergrund: k.schrift,
                    schrift: k.farbe
                )
                if let fall, !manuell, !kompakt {
                    Text("Fall \(fall)")
                        .font(.footnote.weight(.semibold))
                        .opacity(0.9)
                }
            }
        }
        .foregroundStyle(k.schrift)
        .padding(.horizontal, Theme.Abstand.l)
        .padding(.vertical, Theme.Abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(k.farbe, in: form)
        // Im Dunkelmodus hebt ein heller Rand die Fläche vom Hintergrund ab (wichtig für SCHWARZ).
        .overlay(form.strokeBorder(Color.white.opacity(schema == .dark ? 0.55 : 0), lineWidth: 2))
    }

    private var vorlesetext: String {
        switch zustand {
        case .leer:
            String(localized: "Noch keine Sichtung")
        case .vorlaeufig(let k):
            String(localized: "Vorläufig \(k.titel). Es fehlen Angaben.")
        case .sicher(let k, _, let manuell):
            manuell
                ? String(localized: "Kategorie \(k.titel), von Hand gesetzt. \(k.untertitel)")
                : String(localized: "Kategorie \(k.titel), sicher. \(k.untertitel)")
        }
    }
}

/// Kleine Kapsel mit Text (und optional Symbol), z. B. „VORLÄUFIG“.
struct Plakette: View {
    var text: String
    var symbol: String?
    var hintergrund: Color = Theme.tinte
    var schrift: Color = Theme.grund

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
        .font(.caption.weight(.heavy))
        .lineLimit(1)
        .foregroundStyle(schrift)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(hintergrund, in: Capsule())
        .fixedSize()
    }
}

/// Quadratische Marke mit Patientennummer in Kategoriefarbe – für Listenzeilen.
/// Offen = gestrichelter Rahmen; vorläufig = blass mit gestricheltem Farbrand.
struct NummernMarke: View {
    var nummer: Int
    var zustand: KategorieFlaeche.Zustand

    @ScaledMetric(relativeTo: .title2) private var kante: CGFloat = 56
    @Environment(\.colorScheme) private var schema

    private var form: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous) }

    var body: some View {
        Text("\(nummer)")
            .font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .padding(4)
            .frame(width: kante, height: kante)
            .foregroundStyle(schrift)
            .background { hintergrund.clipShape(form) }
            .overlay(rand)
            .accessibilityHidden(true)
    }

    private var schrift: Color {
        if case .sicher(let k, _, _) = zustand { return k.schrift }
        return Theme.tinte
    }

    @ViewBuilder private var hintergrund: some View {
        switch zustand {
        case .sicher(let k, _, _):
            k.farbe
        case .vorlaeufig(let k):
            ZStack {
                k.farbe.opacity(0.2)
                Streifen(farbe: k.farbe.opacity(0.28), breite: 6)
            }
        case .leer:
            Color.clear
        }
    }

    @ViewBuilder private var rand: some View {
        switch zustand {
        case .sicher:
            form.strokeBorder(Color.white.opacity(schema == .dark ? 0.55 : 0), lineWidth: 1.5)
        case .vorlaeufig(let k):
            form.strokeBorder(k == .schwarz ? Theme.tinte : k.farbe, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        case .leer:
            form.strokeBorder(Theme.gedaempft, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
    }
}

#if DEBUG
#Preview("Kategorie-Flächen") {
    ScrollView {
        VStack(spacing: 12) {
            KategorieFlaeche(zustand: .leer)
            KategorieFlaeche(zustand: .vorlaeufig(.rot))
            KategorieFlaeche(zustand: .sicher(.rot, fall: "R2", manuell: false))
            KategorieFlaeche(zustand: .sicher(.gelb, fall: "Y1", manuell: false))
            KategorieFlaeche(zustand: .sicher(.gruen, fall: "G1", manuell: true))
            KategorieFlaeche(zustand: .sicher(.schwarz, fall: "S1", manuell: false))
            HStack {
                NummernMarke(nummer: 1, zustand: .sicher(.rot, fall: nil, manuell: false))
                NummernMarke(nummer: 12, zustand: .vorlaeufig(.rot))
                NummernMarke(nummer: 23, zustand: .leer)
                NummernMarke(nummer: 104, zustand: .sicher(.schwarz, fall: nil, manuell: false))
            }
        }
        .padding()
    }
}

#Preview("Kategorie-Flächen, dunkel, große Schrift") {
    VStack(spacing: 12) {
        KategorieFlaeche(zustand: .vorlaeufig(.gelb))
        KategorieFlaeche(zustand: .sicher(.schwarz, fall: "S1", manuell: false))
    }
    .padding()
    .preferredColorScheme(.dark)
    .dynamicTypeSize(.accessibility2)
}
#endif
