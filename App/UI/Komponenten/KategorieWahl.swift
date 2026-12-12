import SwiftUI
import TriageCore

/// Kategorie von Hand setzen – bewusst zweistufig: erst wählen, dann ausdrücklich bestätigen.
/// Der Mensch hat das letzte Wort, aber nicht aus Versehen.
struct KategorieWahl: View {
    var patientNummer: Int
    /// Aktuell von Hand gesetzt? Dann gibt es „Übersteuerung aufheben“.
    var istVonHand: Bool
    var aktuelle: Kategorie?
    /// `nil` = Übersteuerung aufheben.
    var setzen: (Kategorie?) -> Void

    @State private var auswahl: Kategorie?
    @Environment(\.dismiss) private var schliessen
    @Environment(\.colorScheme) private var schema

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Abstand.m) {
                    Text("Du überschreibst damit die Einschätzung der App. Die Kategorie bleibt, bis du sie wieder freigibst.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.gedaempft)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(Kategorie.anzeigeReihenfolge, id: \.self) { k in
                        Button {
                            auswahl = k
                        } label: {
                            HStack(spacing: Theme.Abstand.m) {
                                Image(systemName: k.symbol)
                                    .font(.title2.weight(.bold))
                                    .frame(width: 34)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(k.titel)
                                        .font(.system(.title, design: .rounded, weight: .heavy))
                                    Text(k.untertitel)
                                        .font(.footnote.weight(.semibold))
                                }
                                Spacer()
                                Image(systemName: auswahl == k ? "largecircle.fill.circle" : "circle")
                                    .font(.title2.weight(.bold))
                            }
                            .foregroundStyle(k.schrift)
                            .padding(.horizontal, Theme.Abstand.l)
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                            .background(k.farbe, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                                    .strokeBorder(Color.white.opacity(schema == .dark ? 0.55 : 0), lineWidth: 2)
                            )
                            .overlay {
                                if auswahl == k {
                                    RoundedRectangle(cornerRadius: Theme.ecke + 4, style: .continuous)
                                        .inset(by: -5)
                                        .strokeBorder(Theme.tinte, lineWidth: 3)
                                }
                            }
                            .opacity(auswahl == nil || auswahl == k ? 1 : 0.5)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(k.titel), \(k.untertitel)")
                        .accessibilityAddTraits(auswahl == k ? .isSelected : [])
                    }

                    if istVonHand {
                        Button {
                            setzen(nil)
                            schliessen()
                        } label: {
                            Label("Übersteuerung aufheben", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(RahmenKnopfStil(minHoehe: Theme.nebenZiel))
                        .padding(.top, Theme.Abstand.s)
                    }
                }
                .padding(Theme.Abstand.l)
                .padding(.bottom, Theme.Abstand.s)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let auswahl {
                        setzen(auswahl)
                        schliessen()
                    }
                } label: {
                    if let auswahl {
                        Label("Patient \(patientNummer) von Hand auf \(auswahl.titel) setzen", systemImage: "hand.raised.fill")
                    } else {
                        Text("Erst eine Kategorie wählen")
                    }
                }
                .buttonStyle(.haupt)
                .disabled(auswahl == nil)
                .padding(.horizontal, Theme.Abstand.l)
                .padding(.vertical, Theme.Abstand.s)
                .background(.bar)
            }
            .navigationTitle("Kategorie von Hand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
            }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.selection, trigger: auswahl)
    }
}

#if DEBUG
#Preview("Kategorie von Hand") {
    Color.clear.sheet(isPresented: .constant(true)) {
        KategorieWahl(patientNummer: 7, istVonHand: true, aktuelle: .gelb, setzen: { _ in })
    }
}
#endif
