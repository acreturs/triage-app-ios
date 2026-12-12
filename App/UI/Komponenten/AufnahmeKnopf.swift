import SwiftUI

/// Der große Aufnahmeknopf.
///
/// Zwei Bedienarten, ohne Umschalten:
/// - **Halten:** drücken = Aufnahme läuft, loslassen = senden (wie ein Funkgerät).
/// - **Tippen:** kurz tippen = Aufnahme läuft weiter, nochmal tippen = senden (Hände frei am Patienten).
///
/// Der Ring um den Knopf zeigt den Pegel – man sieht, dass das Mikrofon etwas hört.
struct AufnahmeKnopf: View {
    var nimmtAuf: Bool
    /// App denkt/übersetzt – Knopf gesperrt.
    var beschaeftigt: Bool
    /// 0 … 1
    var pegel: Float
    var starten: () -> Void
    var beenden: () -> Void

    /// Kürzer als das gilt als Tippen (Aufnahme bleibt an).
    private let tippGrenze: TimeInterval = 0.4
    static let durchmesser: CGFloat = 92

    @State private var druckBeginn: Date?
    @State private var hatMitDiesemDruckGestartet = false
    @Environment(\.accessibilityReduceMotion) private var wenigerBewegung

    private var pegelBegrenzt: CGFloat { CGFloat(min(max(pegel, 0), 1)) }

    var body: some View {
        ZStack {
            // Pegel-Ring
            Circle()
                .fill(Theme.aufnahme.opacity(0.28))
                .scaleEffect(nimmtAuf ? 1.12 + pegelBegrenzt * 0.38 : 1)
                .animation(wenigerBewegung ? nil : .easeOut(duration: 0.12), value: pegelBegrenzt)
                .opacity(nimmtAuf ? 1 : 0)

            Circle()
                .fill(Theme.grund)
            Circle()
                .strokeBorder(Theme.tinte, lineWidth: 4)

            if beschaeftigt {
                ProgressView()
                    .controlSize(.large)
            } else {
                // Kreis = bereit, Quadrat = läuft (Stopp) – Form statt nur Farbe.
                RoundedRectangle(cornerRadius: nimmtAuf ? 8 : 34, style: .continuous)
                    .fill(Theme.aufnahme)
                    .frame(width: nimmtAuf ? 34 : 68, height: nimmtAuf ? 34 : 68)
                    .animation(wenigerBewegung ? nil : .snappy(duration: 0.18), value: nimmtAuf)
            }
        }
        .frame(width: Self.durchmesser, height: Self.durchmesser)
        .scaleEffect(druckBeginn == nil ? 1 : 0.94)
        .contentShape(Circle())
        .gesture(druck)
        .allowsHitTesting(!beschaeftigt)
        .opacity(beschaeftigt ? 0.6 : 1)
        .sensoryFeedback(.impact(weight: .heavy), trigger: nimmtAuf)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(nimmtAuf ? String(localized: "Aufnahme beenden und senden") : String(localized: "Aufnahme starten"))
        .accessibilityValue(beschaeftigt ? String(localized: "App antwortet") : (nimmtAuf ? String(localized: "Aufnahme läuft") : String(localized: "bereit")))
        .accessibilityAction {
            guard !beschaeftigt else { return }
            if nimmtAuf { beenden() } else { starten() }
        }
    }

    /// Ein Druck ohne Mindestweg: `onChanged` kommt sofort beim Berühren, `onEnded` beim Loslassen.
    private var druck: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard druckBeginn == nil else { return }
                druckBeginn = Date()
                if nimmtAuf {
                    hatMitDiesemDruckGestartet = false
                } else {
                    hatMitDiesemDruckGestartet = true
                    starten()
                }
            }
            .onEnded { _ in
                let dauer = Date().timeIntervalSince(druckBeginn ?? Date())
                druckBeginn = nil
                if hatMitDiesemDruckGestartet {
                    // Lang gehalten → loslassen sendet. Kurz getippt → läuft weiter bis zum nächsten Tippen.
                    if dauer >= tippGrenze, nimmtAuf { beenden() }
                } else {
                    beenden()
                }
                hatMitDiesemDruckGestartet = false
            }
    }
}

#if DEBUG
#Preview("Aufnahmeknopf") {
    struct Probe: View {
        @State private var an = false
        var body: some View {
            VStack(spacing: 40) {
                AufnahmeKnopf(nimmtAuf: an, beschaeftigt: false, pegel: 0.6, starten: { an = true }, beenden: { an = false })
                AufnahmeKnopf(nimmtAuf: false, beschaeftigt: true, pegel: 0, starten: {}, beenden: {})
            }
            .padding(60)
        }
    }
    return Probe()
}
#endif
