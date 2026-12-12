import SwiftData
import SwiftUI
import TriageCore
import UIKit

/// Alles zu einem Patienten ansehen und ändern: Kategorie (von Hand), Gruppe, Notiz, Foto, Verlauf.
struct PatientDetailView: View {
    let einsatz: Einsatz
    @Bindable var patient: Patient

    @Environment(\.modelContext) private var kontext
    @Environment(Navigator.self) private var navigator
    @Environment(AppZustand.self) private var app

    @State private var kategorieWahl = false
    @State private var loeschenFragen = false

    private var verlauf: [VerlaufEintrag] {
        VerlaufEintrag.lies(patient.verlaufJSON, regelwerk: app.regelwerk(fuer: einsatz))
    }
    private var checkliste: [ChecklistenZeile] {
        ChecklistenZeile.aus(standJSON: patient.standJSON, regelwerk: app.regelwerk(fuer: einsatz))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Abstand.l) {
                // Kategorie
                VStack(spacing: Theme.Abstand.s) {
                    KategorieFlaeche(zustand: patient.flaeche)
                    Button {
                        navigator.oeffne(.sichtung(einsatz, patient))
                    } label: {
                        Label(
                            patient.hatVerlauf ? String(localized: "Sichtung fortsetzen") : String(localized: "Sichtung beginnen"),
                            systemImage: "mic.fill"
                        )
                    }
                    .buttonStyle(.haupt)
                    Button {
                        kategorieWahl = true
                    } label: {
                        Label(
                            patient.manuellGesetzt ? String(localized: "Von Hand gesetzt – ändern") : String(localized: "Kategorie von Hand setzen"),
                            systemImage: "hand.raised.fill"
                        )
                    }
                    .buttonStyle(RahmenKnopfStil(minHoehe: Theme.nebenZiel))
                }

                // Gruppe
                abschnitt("Gruppe") {
                    Picker("Gruppe", selection: gruppenBindung) {
                        Text("Ohne Gruppe").tag(PersistentIdentifier?.none)
                        ForEach(einsatz.gruppenSortiert) { gruppe in
                            Text(gruppe.name).tag(PersistentIdentifier?.some(gruppe.persistentModelID))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(Theme.tinte)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    if einsatz.gruppen.isEmpty {
                        Text("Gruppen legst du in der Patientenliste über das Menü oben rechts an.")
                            .font(.footnote)
                            .foregroundStyle(Theme.gedaempft)
                    }
                }

                // Notiz
                abschnitt("Notiz") {
                    TextField("z. B. Aussehen, Fundort, Name, Allergien", text: $patient.notiz, axis: .vertical)
                        .lineLimit(2...8)
                        .frame(minHeight: 44, alignment: .topLeading)
                }

                // Foto
                abschnitt("Foto") {
                    FotoAbschnitt(foto: $patient.foto)
                }

                // Checkliste
                if !checkliste.isEmpty {
                    Checkliste(zeilen: checkliste, einklappbar: false)
                }

                // Verlauf
                abschnitt(verlauf.isEmpty ? "Verlauf" : "Verlauf (\(verlauf.count))") {
                    if verlauf.isEmpty {
                        Text("Noch nichts gesagt.")
                            .foregroundStyle(Theme.gedaempft)
                    } else {
                        VerlaufListe(eintraege: verlauf, neuesteZuerst: false)
                    }
                }

                // Angaben
                VStack(alignment: .leading, spacing: 2) {
                    Text("Angelegt \(patient.erstellt.formatted(date: .abbreviated, time: .shortened))")
                    Text("Geändert \(patient.geaendert.formatted(date: .abbreviated, time: .shortened))")
                    if let sprache = patient.sprache, !sprache.isEmpty {
                        Text("Erkannte Sprache: \(sprache.uppercased())")
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.gedaempft)

                Button(role: .destructive) {
                    loeschenFragen = true
                } label: {
                    Label("Patient löschen", systemImage: "trash")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: Theme.nebenZiel)
                }
            }
            .padding(Theme.Abstand.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Patient \(patient.nummer)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .sheet(isPresented: $kategorieWahl) {
            KategorieWahl(
                patientNummer: patient.nummer,
                istVonHand: patient.manuellGesetzt,
                aktuelle: patient.sichereKategorie
            ) { neu in
                patient.setzeVonHand(neu, regelwerk: app.regelwerk(fuer: einsatz))
            }
        }
        .confirmationDialog("Patient \(patient.nummer) löschen?", isPresented: $loeschenFragen, titleVisibility: .visible) {
            Button("Endgültig löschen", role: .destructive, action: loeschen)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Verlauf, Notiz und Foto gehen verloren.")
        }
        .onChange(of: patient.notiz) { patient.geaendert = Date() }
        .onChange(of: patient.foto) { patient.geaendert = Date() }
    }

    private func abschnitt<Inhalt: View>(_ titel: String, @ViewBuilder inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: Theme.Abstand.s) {
            Text(titel)
                .font(.headline)
            Karte {
                VStack(alignment: .leading, spacing: Theme.Abstand.s) {
                    inhalt()
                }
            }
        }
    }

    private var gruppenBindung: Binding<PersistentIdentifier?> {
        Binding(
            get: { patient.gruppe?.persistentModelID },
            set: { neu in
                patient.gruppe = einsatz.gruppen.first { $0.persistentModelID == neu }
                patient.geaendert = Date()
            }
        )
    }

    private func loeschen() {
        // Erst zurück zur Liste, dann löschen – kein Bildschirm zeigt mehr auf den gelöschten Patienten.
        let weg = patient
        navigator.zurueckZumEinsatz()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            einsatz.loesche(weg, in: kontext)
        }
    }
}

#if DEBUG
#Preview("Patient – ROT mit Verlauf") {
    NavigationStack {
        PatientDetailView(einsatz: Vorschau.einsatz, patient: Vorschau.einsatz.patienten.first { $0.nummer == 1 }!)
    }
    .vorschauUmgebung()
}

#Preview("Patient – offen, dunkel") {
    NavigationStack {
        PatientDetailView(einsatz: Vorschau.einsatz, patient: Vorschau.einsatz.patienten.first { $0.nummer == 4 }!)
    }
    .vorschauUmgebung()
    .preferredColorScheme(.dark)
}
#endif
