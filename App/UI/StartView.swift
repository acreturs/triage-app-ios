import SwiftData
import SwiftUI
import TriageCore

/// Wurzel der App: letzte Einsätze fortsetzen oder neuen Einsatz beginnen.
/// Besitzt den NavigationStack; alle weiteren Bildschirme hängen an `Ziel`.
struct StartView: View {
    @Environment(\.modelContext) private var kontext
    @Environment(AppZustand.self) private var app
    @Query(sort: \Einsatz.erstellt, order: .reverse) private var einsaetze: [Einsatz]

    @State private var navigator = Navigator()
    @State private var neuerEinsatz = false
    @State private var einstellungen = false
    @State private var loeschKandidat: Einsatz?

    var body: some View {
        NavigationStack(path: $navigator.pfad) {
            List {
                Section {
                    Button {
                        neuerEinsatz = true
                    } label: {
                        Label("Neuer Einsatz", systemImage: "plus")
                    }
                    .buttonStyle(.haupt)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    Button {
                        einstellungen = true
                    } label: {
                        HStack(spacing: Theme.Abstand.m) {
                            Image(systemName: app.modelle.backend == .attrappe ? "exclamationmark.triangle.fill" : "cpu")
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.modelle.backend.anzeigename)
                                    .font(.subheadline.weight(.semibold))
                                Text(app.modelle.statusText)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.gedaempft)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(Theme.gedaempft)
                        }
                        .foregroundStyle(Theme.tinte)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Einstellungen öffnen")
                } header: {
                    Text("Modell")
                }

                if einsaetze.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "Noch kein Einsatz",
                            systemImage: "cross.case",
                            description: Text("Mit „Neuer Einsatz“ wählst du das Regelwerk und beschreibst kurz die Lage. Danach geht es direkt zum ersten Patienten.")
                        )
                    }
                } else {
                    Section("Letzte Einsätze") {
                        ForEach(einsaetze) { einsatz in
                            NavigationLink(value: Ziel.einsatz(einsatz)) {
                                EinsatzZeile(einsatz: einsatz, regelwerkName: app.regelwerk(fuer: einsatz)?.name)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    loeschKandidat = einsatz
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Sichtung")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        einstellungen = true
                    } label: {
                        Label("Einstellungen", systemImage: "gearshape")
                    }
                }
            }
            .navigationDestination(for: Ziel.self) { ziel in
                switch ziel {
                case .einsatz(let einsatz):
                    EinsatzView(einsatz: einsatz)
                case .sichtung(let einsatz, let patient):
                    SichtungView(einsatz: einsatz, patient: patient)
                        // eigene Identität je Patient: „Nächster Patient“ beginnt garantiert mit frischer Sitzung
                        .id(patient.persistentModelID)
                case .detail(let einsatz, let patient):
                    PatientDetailView(einsatz: einsatz, patient: patient)
                }
            }
        }
        .environment(navigator)
        .sheet(isPresented: $neuerEinsatz) {
            NeuerEinsatzView { einsatz in
                navigator.pfad = [.einsatz(einsatz)]
            }
        }
        .sheet(isPresented: $einstellungen) {
            NavigationStack {
                EinstellungenView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { einstellungen = false }
                        }
                    }
            }
        }
        .confirmationDialog(
            "Einsatz mit allen Patienten löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            titleVisibility: .visible,
            presenting: loeschKandidat
        ) { einsatz in
            Button("\(einsatz.patienten.count) Patienten endgültig löschen", role: .destructive) {
                kontext.delete(einsatz)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { einsatz in
            Text(einsatz.titel)
        }
    }
}

/// Zeile in „Letzte Einsätze“: Titel, Datum, Regelwerk und die Zähler in Kurzform (immer mit Wort).
private struct EinsatzZeile: View {
    let einsatz: Einsatz
    var regelwerkName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(einsatz.titel)
                .font(.headline)
                .lineLimit(2)
            Text(unterzeile)
                .font(.subheadline)
                .foregroundStyle(Theme.gedaempft)
            HStack(spacing: 6) {
                ForEach(Kategorie.anzeigeReihenfolge, id: \.self) { k in
                    let n = einsatz.anzahl(k)
                    if n > 0 {
                        Plakette(text: "\(n) \(k.titel)", hintergrund: k.farbe, schrift: k.schrift)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    }
                }
                if einsatz.anzahlOffen > 0 {
                    Text("\(einsatz.anzahlOffen) OFFEN")
                        .font(.caption.weight(.heavy))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .overlay(Capsule().strokeBorder(Theme.gedaempft, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                }
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: Theme.hauptZiel, alignment: .leading)
    }

    private var unterzeile: String {
        var teile = [einsatz.erstellt.formatted(date: .abbreviated, time: .shortened)]
        if let regelwerkName { teile.append(regelwerkName) }
        teile.append(String(localized: "\(einsatz.patienten.count) Patienten"))
        return teile.joined(separator: " · ")
    }
}

// MARK: - Neuer Einsatz

/// Zwei Schritte: Regelwerk wählen → Lage beschreiben (überspringbar). Danach direkt in den Einsatz.
struct NeuerEinsatzView: View {
    var angelegt: (Einsatz) -> Void

    @Environment(AppZustand.self) private var app
    @Environment(\.modelContext) private var kontext
    @Environment(\.dismiss) private var schliessen
    @State private var gewaehlteID: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Abstand.m) {
                    Text("Nach diesem Regelwerk fragt die App nach und bestimmt die Kategorie. Es gilt für den ganzen Einsatz.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.gedaempft)

                    if app.regelwerke.isEmpty {
                        ContentUnavailableView(
                            "Kein Regelwerk gefunden",
                            systemImage: "exclamationmark.triangle",
                            description: Text("In der App ist kein Regelwerk hinterlegt.")
                        )
                    }

                    // Regelwerke, die nicht geladen werden konnten – nicht verschweigen.
                    ForEach(app.regelwerkFehler.keys.sorted(), id: \.self) { datei in
                        Label {
                            Text("\(datei) nicht geladen: \(app.regelwerkFehler[datei] ?? "")")
                                .font(.footnote)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                    }

                    ForEach(app.regelwerke, id: \.id) { regelwerk in
                        Button {
                            gewaehlteID = regelwerk.id
                        } label: {
                            HStack(alignment: .center, spacing: Theme.Abstand.m) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(regelwerk.name)
                                        .font(Theme.titel)
                                    if let hinweis = regelwerk.hinweis, !hinweis.isEmpty {
                                        Text(hinweis)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.gedaempft)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Theme.gedaempft)
                            }
                            .padding(Theme.Abstand.l)
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                            .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                                    .strokeBorder(Theme.tinte, lineWidth: 2)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.Abstand.l)
            }
            .navigationTitle("Regelwerk wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
            }
            .navigationDestination(item: $gewaehlteID) { id in
                LageEingabe(
                    titel: String(localized: "Lage beschreiben"),
                    anfang: "",
                    fertigTitel: String(localized: "Einsatz starten"),
                    ueberspringbar: true
                ) { lage in
                    let einsatz = Einsatz(regelwerkID: id, lage: lage)
                    kontext.insert(einsatz)
                    schliessen()
                    angelegt(einsatz)
                }
            }
        }
    }
}

// MARK: - Lage beschreiben / bearbeiten

/// Textfeld für die Lagebeschreibung. Wird beim Anlegen und später zum Ändern benutzt.
/// Die Lage ist Hintergrundwissen für die App („Busunfall, viele sprechen Englisch“) – kein Pflichtfeld.
struct LageEingabe: View {
    var titel: String
    var anfang: String
    var fertigTitel: String
    var ueberspringbar: Bool
    var fertig: (String) -> Void

    @State private var text = ""
    @State private var geladen = false
    @FocusState private var fokus: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Abstand.m) {
                Text("Was ist passiert, wo, wie viele ungefähr? Die App nutzt das als Hintergrund. Du kannst es jederzeit ändern.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.gedaempft)

                TextField("z. B. Busunfall A9 bei Garching, ca. 30 Verletzte, viele sprechen nur Englisch", text: $text, axis: .vertical)
                    .lineLimit(5...12)
                    .font(.title3)
                    .focused($fokus)
                    .padding(Theme.Abstand.m)
                    .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous)
                            .strokeBorder(Theme.tinte, lineWidth: 2)
                    )

                Label("Zum Diktieren die Mikrofon-Taste der Tastatur antippen und einfach sprechen.", systemImage: "mic.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.gedaempft)
            }
            .padding(Theme.Abstand.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Theme.Abstand.s) {
                Button(fertigTitel) {
                    fertig(text.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .buttonStyle(.haupt)

                if ueberspringbar {
                    Button("Überspringen") { fertig("") }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: Theme.nebenZiel)
                }
            }
            .padding(.horizontal, Theme.Abstand.l)
            .padding(.vertical, Theme.Abstand.s)
            .background(.bar)
        }
        .navigationTitle(titel)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !geladen else { return }
            geladen = true
            text = anfang
            fokus = true
        }
    }
}

#if DEBUG
#Preview("Start") {
    StartView()
        .vorschauUmgebung()
}

#Preview("Neuer Einsatz") {
    NeuerEinsatzView { _ in }
        .vorschauUmgebung()
}

#Preview("Lage") {
    NavigationStack {
        LageEingabe(titel: "Lage beschreiben", anfang: "", fertigTitel: "Einsatz starten", ueberspringbar: true) { _ in }
    }
}
#endif
