import SwiftUI
import TriageCore

/// Welche Patienten die Liste zeigt.
enum PatientenFilter: Hashable {
    case alle
    case kategorie(Kategorie)
    case offen
}

/// Zähler pro Kategorie + „offen“. Jede Kachel ist zugleich ein Filter (antippen = nur diese zeigen,
/// nochmal antippen = wieder alle). Zahl groß, Wort darunter – auf einen Blick für die Lagemeldung.
struct ZaehlerLeiste: View {
    var anzahl: [Kategorie: Int]
    var offen: Int
    @Binding var filter: PatientenFilter

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Kategorie.anzeigeReihenfolge, id: \.self) { k in
                kachel(
                    zahl: anzahl[k] ?? 0,
                    wort: k.titel,
                    ziel: .kategorie(k),
                    hintergrund: k.farbe,
                    schrift: k.schrift,
                    gestrichelt: false
                )
            }
            kachel(
                zahl: offen,
                wort: String(localized: "OFFEN"),
                ziel: .offen,
                hintergrund: .clear,
                schrift: Theme.tinte,
                gestrichelt: true
            )
        }
    }

    private func kachel(zahl: Int, wort: String, ziel: PatientenFilter, hintergrund: Color, schrift: Color, gestrichelt: Bool) -> some View {
        let gewaehlt = filter == ziel
        let form = RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous)
        return Button {
            filter = gewaehlt ? .alle : ziel
        } label: {
            VStack(spacing: 0) {
                Text("\(zahl)")
                    .font(Theme.zahl)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(wort)
                    .font(.caption2.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .foregroundStyle(schrift)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: Theme.hauptZiel)
            .background(hintergrund, in: form)
            .overlay {
                if gestrichelt {
                    form.strokeBorder(Theme.gedaempft, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                } else {
                    // heller Rand, damit SCHWARZ auch im Dunkelmodus als Kachel erkennbar bleibt
                    form.strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                }
            }
            // Auswahl: kräftiger Außenring; die anderen treten zurück.
            .overlay {
                if gewaehlt {
                    form.inset(by: -4).strokeBorder(Theme.tinte, lineWidth: 3)
                }
            }
            .opacity(filter == .alle || gewaehlt ? 1 : 0.45)
            .contentShape(form)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(wort): \(zahl)")
        .accessibilityHint(gewaehlt ? String(localized: "Filter aufheben") : String(localized: "Nur diese Patienten zeigen"))
        .accessibilityAddTraits(gewaehlt ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Zählerleiste") {
    struct Probe: View {
        @State private var filter: PatientenFilter = .alle
        var body: some View {
            ZaehlerLeiste(anzahl: [.rot: 3, .gelb: 5, .gruen: 12, .schwarz: 1], offen: 2, filter: $filter)
                .padding()
        }
    }
    return Probe()
}
#endif
