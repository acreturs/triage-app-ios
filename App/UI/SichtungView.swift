import SwiftData
import SwiftUI
import TriageCore
import UIKit

/// Sprech-Bildschirm (Kern der App): ein Patient, eine Sitzung.
/// Hält die `TriageSitzung` und reicht eine Momentaufnahme an `SichtungInhalt` weiter.
struct SichtungView: View {
    let einsatz: Einsatz
    let patient: Patient

    @Environment(AppZustand.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.modelContext) private var kontext
    @State private var sitzung: TriageSitzung?

    var body: some View {
        Group {
            if let sitzung, let regelwerk = app.regelwerk(fuer: einsatz) {
                SichtungInhalt(
                    zustand: SichtungZustand(sitzung: sitzung, patient: patient, regelwerk: regelwerk),
                    aktionen: aktionen(sitzung)
                )
            } else if app.regelwerk(fuer: einsatz) == nil {
                ContentUnavailableView(
                    "Regelwerk fehlt",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Das Regelwerk „\(einsatz.regelwerkID)“ dieses Einsatzes ist nicht geladen. Ohne Regelwerk wird nicht gesichtet. Kategorie bitte von Hand in den Patientendetails setzen.")
                )
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Patient \(patient.nummer)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard sitzung == nil, let regelwerk = app.regelwerk(fuer: einsatz) else { return }
            // Die Sitzung liest Stand, Verlauf und die Vorlesen-Einstellung selbst (UserDefaults "vorlesen").
            let neu = TriageSitzung(patient: patient, einsatz: einsatz, regelwerk: regelwerk, modell: app.modellFuerSitzung())
            sitzung = neu
        }
        // Bildschirm bleibt an, solange gesichtet wird (Handschuhe, kein Entsperren zwischendurch).
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            // Läuft noch eine Aufnahme, wird sie sauber beendet statt abgeschnitten.
            if let sitzung, sitzung.phase == .nimmtAuf {
                Task { await sitzung.aufnahmeBeenden() }
            }
        }
    }

    @MainActor
    private func aktionen(_ sitzung: TriageSitzung) -> SichtungAktionen {
        SichtungAktionen(
            aufnahmeStarten: { sitzung.aufnahmeStarten() },
            aufnahmeBeenden: { Task { await sitzung.aufnahmeBeenden() } },
            sende: { text in Task { await sitzung.sende(text: text) } },
            // setzt Patient.kategorie + manuellGesetzt; nil = wieder der App überlassen
            kategorieSetzen: { sitzung.kategorieSetzen($0) },
            zuruecksetzen: { sitzung.zuruecksetzen() },
            vorlesenUmschalten: { sitzung.vorlesen.toggle() },
            fertig: { navigator.zurueckZumEinsatz() },
            naechsterPatient: {
                // Gleiche Gruppe wie der aktuelle Patient – man arbeitet meist eine Ablage ab.
                let naechster = einsatz.neuerPatient(gruppe: patient.gruppe, in: kontext)
                navigator.ersetzeOben(.sichtung(einsatz, naechster))
            },
            details: { navigator.oeffne(.detail(einsatz, patient)) }
        )
    }
}

/// Was der Sprech-Bildschirm auslösen kann.
struct SichtungAktionen {
    var aufnahmeStarten: () -> Void = {}
    var aufnahmeBeenden: () -> Void = {}
    var sende: (String) -> Void = { _ in }
    var kategorieSetzen: (Kategorie?) -> Void = { _ in }
    var zuruecksetzen: () -> Void = {}
    var vorlesenUmschalten: () -> Void = {}
    var fertig: () -> Void = {}
    var naechsterPatient: () -> Void = {}
    var details: () -> Void = {}
}

/// Reine Darstellung des Sprech-Bildschirms.
///
/// Aufbau von oben nach unten = Reihenfolge der Wichtigkeit:
/// 1. Kategorie-Fläche (fest oben, immer sichtbar)
/// 2. Maßnahme (wenn nötig) und aktuelle Rückfrage, groß
/// 3. Checkliste, Verlauf (scrollen)
/// 4. unten fest in Daumenreichweite: Status, Aufnahmeknopf, „Fertig“, „Nächster Patient“
struct SichtungInhalt: View {
    var zustand: SichtungZustand
    var aktionen: SichtungAktionen

    @State private var tippen = false
    @State private var text = ""
    @State private var kategorieWahl = false
    @State private var zuruecksetzenFragen = false
    @State private var aufnahmeBeginn: Date?
    @FocusState private var textFokus: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Abstand.m) {
                ForEach(zustand.massnahmen, id: \.self) { massnahme in
                    MassnahmeHinweis(text: massnahme)
                }
                frageKarte
                if !zustand.hinweise.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Nicht übernommen – bitte nochmal sagen", systemImage: "exclamationmark.bubble.fill")
                            .font(.subheadline.weight(.bold))
                        ForEach(zustand.hinweise, id: \.self) { hinweis in
                            Text(hinweis)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(Theme.Abstand.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                            .strokeBorder(Theme.tinte, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    )
                    .accessibilityElement(children: .combine)
                }
                if !zustand.checkliste.isEmpty {
                    Checkliste(zeilen: zustand.checkliste)
                }
                if zustand.verlauf.isEmpty {
                    Text("Beispiel: „Mann, etwa 40, liegt am Boden, atmet schnell, kein Puls am Handgelenk.“ Die App fragt nach, bis die Kategorie sicher ist.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.gedaempft)
                        .padding(.top, Theme.Abstand.s)
                } else {
                    Text("Verlauf")
                        .font(.headline)
                        .padding(.top, Theme.Abstand.s)
                    VerlaufListe(eintraege: zustand.verlauf)
                }
            }
            .padding(.horizontal, Theme.Abstand.l)
            .padding(.vertical, Theme.Abstand.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            Button {
                kategorieWahl = true
            } label: {
                KategorieFlaeche(zustand: zustand.flaeche)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Kategorie von Hand setzen")
            .padding(.horizontal, Theme.Abstand.l)
            .padding(.vertical, Theme.Abstand.s)
            .background(Theme.grund)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { fussleiste }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    aktionen.vorlesenUmschalten()
                } label: {
                    Image(systemName: zustand.vorlesen ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .accessibilityLabel("Rückfragen vorlesen")
                .accessibilityValue(zustand.vorlesen ? "an" : "aus")

                Menu {
                    Button {
                        aktionen.details()
                    } label: {
                        Label("Details, Notiz, Foto", systemImage: "person.text.rectangle")
                    }
                    Button {
                        kategorieWahl = true
                    } label: {
                        Label("Kategorie von Hand setzen", systemImage: "hand.raised")
                    }
                    Button(role: .destructive) {
                        zuruecksetzenFragen = true
                    } label: {
                        Label("Sichtung neu beginnen", systemImage: "arrow.counterclockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Mehr")
            }
        }
        .sheet(isPresented: $kategorieWahl) {
            KategorieWahl(
                patientNummer: zustand.patientNummer,
                istVonHand: zustand.manuell,
                aktuelle: zustand.kategorie,
                setzen: aktionen.kategorieSetzen
            )
        }
        .confirmationDialog(
            "Sichtung für Patient \(zustand.patientNummer) neu beginnen?",
            isPresented: $zuruecksetzenFragen,
            titleVisibility: .visible
        ) {
            Button("Verlauf und Checkliste leeren", role: .destructive) { aktionen.zuruecksetzen() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Alles bisher Gesagte zu diesem Patienten wird verworfen.")
        }
        .onChange(of: zustand.nimmtAuf) { _, laeuft in
            aufnahmeBeginn = laeuft ? Date() : nil
        }
        // Spürbare Quittung, wenn die Kategorie feststeht – man muss nicht hinsehen.
        .sensoryFeedback(.success, trigger: zustand.kategorie)
        .sensoryFeedback(.error, trigger: zustand.fehlertext) { _, neu in neu != nil }
    }

    // MARK: Rückfrage

    @ViewBuilder private var frageKarte: some View {
        if let frage = zustand.frage {
            VStack(alignment: .leading, spacing: Theme.Abstand.s) {
                Label(
                    zustand.nachhaken ? String(localized: "Nochmal genauer") : String(localized: "Rückfrage"),
                    systemImage: zustand.nachhaken ? "arrow.triangle.2.circlepath" : "questionmark.bubble.fill"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.gedaempft)

                Text(frage)
                    .font(Theme.frage)
                    .fixedSize(horizontal: false, vertical: true)

                if let original = zustand.frageOriginal {
                    Text(original)
                        .font(.body)
                        .foregroundStyle(Theme.gedaempft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Theme.Abstand.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                    .strokeBorder(Theme.tinte, lineWidth: 2)
            )
            .accessibilityElement(children: .combine)
        } else if zustand.kategorie != nil {
            Label(
                zustand.manuell
                    ? String(localized: "Von Hand gesetzt. Weiter zum nächsten Patienten.")
                    : String(localized: "Kategorie steht fest. Weiter zum nächsten Patienten."),
                systemImage: "checkmark.circle.fill"
            )
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Abstand.m)
            .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
        }
    }

    // MARK: Fußleiste

    private var fussleiste: some View {
        VStack(spacing: Theme.Abstand.s) {
            statusZeile

            if tippen {
                HStack(spacing: Theme.Abstand.s) {
                    TextField("Antwort tippen …", text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($textFokus)
                        .submitLabel(.send)
                        .padding(.horizontal, Theme.Abstand.m)
                        .frame(minHeight: Theme.nebenZiel)
                        .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous)
                                .strokeBorder(Theme.linie, lineWidth: 1)
                        )
                    Button {
                        senden()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(Theme.grund)
                            .frame(width: Theme.nebenZiel, height: Theme.nebenZiel)
                            .background(Theme.tinte, in: Circle())
                    }
                    .disabled(textLeer || zustand.beschaeftigt || zustand.nimmtAuf)
                    .opacity(textLeer || zustand.beschaeftigt || zustand.nimmtAuf ? 0.4 : 1)
                    .accessibilityLabel("Senden")
                }
            }

            HStack(alignment: .center, spacing: Theme.Abstand.m) {
                Button {
                    aktionen.fertig()
                } label: {
                    Label("Fertig", systemImage: "list.bullet")
                        .labelStyle(GestapeltesEtikett())
                }
                .buttonStyle(.rahmen)
                .accessibilityHint("Zurück zur Patientenliste")

                AufnahmeKnopf(
                    nimmtAuf: zustand.nimmtAuf,
                    beschaeftigt: zustand.beschaeftigt,
                    pegel: zustand.pegel,
                    starten: aktionen.aufnahmeStarten,
                    beenden: aktionen.aufnahmeBeenden
                )

                Button {
                    aktionen.naechsterPatient()
                } label: {
                    Label("Nächster", systemImage: "person.fill.badge.plus")
                        .labelStyle(GestapeltesEtikett())
                }
                // Steht die Kategorie fest, wird „Nächster“ zur Hauptaktion.
                .buttonStyle(HauptKnopfStil(
                    farbe: zustand.kategorie != nil ? Theme.tinte : Theme.flaeche,
                    schrift: zustand.kategorie != nil ? Theme.grund : Theme.tinte
                ))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                        .strokeBorder(Theme.tinte, lineWidth: 2)
                        .allowsHitTesting(false)
                )
                .disabled(zustand.nimmtAuf || zustand.beschaeftigt)
                .accessibilityLabel("Nächster Patient")
            }
        }
        .padding(.horizontal, Theme.Abstand.l)
        .padding(.top, Theme.Abstand.s)
        .padding(.bottom, Theme.Abstand.s)
        .background(.bar)
    }

    private var statusZeile: some View {
        HStack(spacing: Theme.Abstand.s) {
            Group {
                if let fehler = zustand.fehlertext {
                    Label(fehler, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, Theme.Abstand.m)
                        .padding(.vertical, 6)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous)
                                .strokeBorder(Theme.tinte, lineWidth: 2)
                        )
                } else {
                    switch zustand.phase {
                    case .nimmtAuf:
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                                .symbolEffect(.variableColor.iterative, isActive: true)
                            if let aufnahmeBeginn {
                                Text(aufnahmeBeginn, style: .timer)
                                    .monospacedDigit()
                            }
                            Text("· loslassen oder tippen sendet")
                                .fontWeight(.regular)
                        }
                        .font(.subheadline.weight(.heavy))
                    case .denkt:
                        Label("Denkt …", systemImage: "ellipsis")
                            .symbolEffect(.pulse, isActive: true)
                            .font(.subheadline.weight(.heavy))
                    case .uebersetzt:
                        Label("Übersetzt …", systemImage: "character.bubble")
                            .symbolEffect(.pulse, isActive: true)
                            .font(.subheadline.weight(.heavy))
                    default:
                        Text(bereitText)
                            .font(.subheadline)
                            .foregroundStyle(Theme.gedaempft)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.updatesFrequently)

            Button {
                tippen.toggle()
                textFokus = tippen
            } label: {
                Image(systemName: tippen ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.title3)
                    .frame(width: 52, height: 44)
                    .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.eckeKlein, style: .continuous))
                    .foregroundStyle(Theme.tinte)
            }
            .accessibilityLabel(tippen ? "Tastatur schließen" : "Tippen statt sprechen")
        }
        .frame(minHeight: 44)
    }

    private var bereitText: String {
        if let dauer = zustand.letzteAntwortzeit {
            let sekunden = dauer.formatted(.number.precision(.fractionLength(1)))
            return String(localized: "Halten oder tippen · letzte Antwort \(sekunden) s")
        }
        return String(localized: "Knopf halten oder antippen und sprechen")
    }

    private var textLeer: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func senden() {
        guard !textLeer else { return }
        aktionen.sende(text.trimmingCharacters(in: .whitespacesAndNewlines))
        text = ""
    }
}

/// Maßnahmen-Hinweis: das Einzige, was sofort mit den Händen zu tun ist – darum maximal auffällig,
/// aber bewusst NICHT in einer Kategoriefarbe (keine Verwechslung mit der Sichtung).
struct MassnahmeHinweis: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Abstand.m) {
            Image(systemName: "cross.case.fill")
                .font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 2) {
                Text("MASSNAHME JETZT")
                    .font(.caption.weight(.heavy))
                Text(text)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.grund)
        .padding(Theme.Abstand.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tinte, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Symbol über Text – passt in die schmalen Knöpfe links und rechts vom Aufnahmeknopf.
struct GestapeltesEtikett: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 2) {
            configuration.icon
                .font(.title3.weight(.bold))
            configuration.title
                .font(.system(.callout, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

#if DEBUG
#Preview("Sichtung – vorläufig, Rückfrage") {
    NavigationStack {
        SichtungInhalt(zustand: Vorschau.zustandVorlaeufig, aktionen: SichtungAktionen())
            .navigationTitle("Patient 7")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Sichtung – ROT sicher, Maßnahme") {
    NavigationStack {
        SichtungInhalt(zustand: Vorschau.zustandRot, aktionen: SichtungAktionen())
            .navigationTitle("Patient 7")
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Sichtung – Aufnahme läuft, dunkel") {
    NavigationStack {
        SichtungInhalt(zustand: Vorschau.zustandAufnahme, aktionen: SichtungAktionen())
            .navigationTitle("Patient 8")
            .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.dark)
}

#Preview("Sichtung – leer, große Schrift") {
    NavigationStack {
        SichtungInhalt(zustand: SichtungZustand(patientNummer: 9), aktionen: SichtungAktionen())
            .navigationTitle("Patient 9")
            .navigationBarTitleDisplayMode(.inline)
    }
    .dynamicTypeSize(.accessibility1)
}

#Preview("Sichtung – mit Sitzung (Attrappe)") {
    NavigationStack {
        SichtungView(einsatz: Vorschau.einsatz, patient: Vorschau.einsatz.patienten[0])
    }
    .vorschauUmgebung()
}
#endif
