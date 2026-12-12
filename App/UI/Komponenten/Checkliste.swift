import SwiftUI

/// Checkliste der Punkte des Regelwerks: Haken + Wert + wörtliches Zitat.
/// Das Zitat zeigt, woher die App den Wert hat – so lässt sich ein Hörfehler sofort erkennen.
struct Checkliste: View {
    var zeilen: [ChecklistenZeile]
    /// Einklappbar (Sprech-Bildschirm) oder fest offen (Detail).
    var einklappbar = true

    @State private var offen = true

    private var erledigt: Int { zeilen.filter(\.erledigt).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if einklappbar {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { offen.toggle() }
                } label: {
                    kopf
                }
                .buttonStyle(.plain)
                .accessibilityHint(offen ? String(localized: "Einklappen") : String(localized: "Ausklappen"))
            } else {
                kopf
            }

            if offen || !einklappbar {
                Divider()
                VStack(alignment: .leading, spacing: Theme.Abstand.m) {
                    ForEach(zeilen) { zeile in
                        ChecklistenReihe(zeile: zeile)
                    }
                }
                .padding(Theme.Abstand.m)
            }
        }
        .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
    }

    private var kopf: some View {
        HStack {
            Text("Checkliste")
                .font(.headline)
            Text("\(erledigt) von \(zeilen.count)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.gedaempft)
            Spacer()
            if einklappbar {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .rotationEffect(.degrees(offen ? 180 : 0))
                    .foregroundStyle(Theme.gedaempft)
            }
        }
        .padding(.horizontal, Theme.Abstand.m)
        .frame(minHeight: Theme.nebenZiel)
        .contentShape(Rectangle())
    }
}

private struct ChecklistenReihe: View {
    var zeile: ChecklistenZeile
    @ScaledMetric(relativeTo: .body) private var kreis: CGFloat = 26

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Abstand.m) {
            zeichen
                .frame(width: kreis, height: kreis)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(zeile.text)
                        .font(.body.weight(zeile.erledigt || zeile.dran ? .semibold : .regular))
                        .foregroundStyle(zeile.erledigt || zeile.dran ? Theme.tinte : Theme.gedaempft)
                    if let wert = zeile.wert {
                        Text(wert)
                            .font(.body.weight(.heavy))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 1)
                            .background(Theme.tinte, in: Capsule())
                            .foregroundStyle(Theme.grund)
                    }
                }
                if let zitat = zeile.zitat, zeile.erledigt {
                    Text("„\(zitat)“")
                        .font(.subheadline)
                        .italic()
                        .foregroundStyle(Theme.gedaempft)
                } else if zeile.dran {
                    Text("wird gerade gefragt")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.gedaempft)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(vorlesetext)
    }

    @ViewBuilder private var zeichen: some View {
        if zeile.erledigt {
            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .foregroundStyle(Theme.tinte)
        } else if zeile.dran {
            Image(systemName: "questionmark.circle")
                .resizable()
                .fontWeight(.bold)
                .foregroundStyle(Theme.tinte)
        } else {
            Image(systemName: "circle")
                .resizable()
                .foregroundStyle(Theme.gedaempft.opacity(0.6))
        }
    }

    private var vorlesetext: String {
        if let wert = zeile.wert {
            return String(localized: "\(zeile.text): \(wert)")
        }
        return zeile.dran
            ? String(localized: "\(zeile.text): wird gerade gefragt")
            : String(localized: "\(zeile.text): offen")
    }
}

#if DEBUG
#Preview("Checkliste") {
    ScrollView {
        Checkliste(zeilen: Vorschau.checkliste)
            .padding()
    }
}
#endif
