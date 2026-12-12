import SwiftUI
import TriageCore

/// Eine Sprechblase im Verlauf.
/// - `.gehoert`: rechts, das, was die App verstanden hat (Wortlaut).
/// - `.app`: links, Rückfrage oder Ergebnis der App.
struct ChatBlase<Inhalt: View>: View {
    enum Seite { case gehoert, app }

    var seite: Seite
    /// Kleine Zeile über der Blase, z. B. „Gehört · EN · 14:32“.
    var kopf: String
    @ViewBuilder var inhalt: Inhalt

    var body: some View {
        VStack(alignment: seite == .gehoert ? .trailing : .leading, spacing: 3) {
            Text(kopf)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.gedaempft)
            inhalt
                .font(.body)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Theme.Abstand.m)
                .padding(.vertical, 10)
                .foregroundStyle(seite == .gehoert ? Theme.grund : Theme.tinte)
                .background(
                    seite == .gehoert ? Theme.tinte : Theme.flaeche,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay {
                    if seite == .app {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.linie, lineWidth: 1)
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: seite == .gehoert ? .trailing : .leading)
        .padding(seite == .gehoert ? .leading : .trailing, 36)
        .accessibilityElement(children: .combine)
    }
}

/// Der ganze Verlauf als Chat. Neuester Schritt oben: die aktuelle Rückfrage steht darüber groß,
/// direkt darunter das zuletzt Gesagte – ohne Scrollen.
struct VerlaufListe: View {
    var eintraege: [VerlaufEintrag]
    var neuesteZuerst = true

    private var sortiert: [VerlaufEintrag] { neuesteZuerst ? eintraege.reversed() : eintraege }

    var body: some View {
        VStack(spacing: Theme.Abstand.m) {
            ForEach(sortiert) { e in
                VStack(spacing: Theme.Abstand.s) {
                    ChatBlase(seite: .gehoert, kopf: gehoertKopf(e)) {
                        Text(e.wortlaut.isEmpty ? String(localized: "(nichts verstanden)") : "„\(e.wortlaut)“")
                    }
                    ChatBlase(seite: .app, kopf: String(localized: "App")) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let k = e.kategorie {
                                ErgebnisZeile(kategorie: k, sicher: true)
                            } else {
                                ErgebnisZeile(kategorie: e.vorlaeufig, sicher: false)
                            }
                            if let frage = e.appFrage {
                                Text(frage)
                                    .fontWeight(.semibold)
                            }
                            if !e.verworfen.isEmpty {
                                // Die Belegprüfung hat das Zitat zu diesen Punkten nicht im Gesagten gefunden.
                                Label(
                                    String(localized: "Nicht übernommen: \(e.verworfen.joined(separator: ", "))"),
                                    systemImage: "exclamationmark.bubble"
                                )
                                .font(.subheadline)
                                .foregroundStyle(Theme.gedaempft)
                            }
                        }
                    }
                }
            }
        }
    }

    private func gehoertKopf(_ e: VerlaufEintrag) -> String {
        var teile = [String(localized: "Gehört")]
        if let s = e.sprache, !s.isEmpty, s.lowercased() != "de" { teile.append(s.uppercased()) }
        teile.append(e.zeit.formatted(date: .omitted, time: .shortened))
        return teile.joined(separator: " · ")
    }
}

/// „→ ROT (sicher)“ bzw. „vorläufig ROT“ als kleine Zeile mit Farbmarke + Text.
private struct ErgebnisZeile: View {
    var kategorie: Kategorie
    var sicher: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(kategorie.titel)
                .font(.subheadline.weight(.heavy))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .foregroundStyle(sicher ? kategorie.schrift : Theme.tinte)
                .background {
                    if sicher {
                        Capsule().fill(kategorie.farbe)
                    } else {
                        Capsule().strokeBorder(Theme.tinte, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                }
            Text(sicher ? "sicher" : "vorläufig")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.gedaempft)
        }
    }
}

#if DEBUG
#Preview("Verlauf") {
    ScrollView {
        VerlaufListe(eintraege: Vorschau.verlauf)
            .padding()
    }
}
#endif
