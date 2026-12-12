import SwiftData
import SwiftUI
import TriageCore

/// Übersicht eines Einsatzes: Lage, Zähler, Patientenliste, großer Knopf „+ Patient“.
struct EinsatzView: View {
    @Bindable var einsatz: Einsatz

    @Environment(\.modelContext) private var kontext
    @Environment(Navigator.self) private var navigator
    @Environment(AppZustand.self) private var app

    enum Ordnung: String, CaseIterable, Identifiable {
        case gruppe, kategorie
        var id: String { rawValue }
        var titel: String {
            switch self {
            case .gruppe: String(localized: "Nach Gruppe")
            case .kategorie: String(localized: "Nach Kategorie")
            }
        }
    }

    @AppStorage("einsatz.ordnung") private var ordnung: Ordnung = .gruppe
    @State private var suche = ""
    @State private var filter: PatientenFilter = .alle
    /// Neue Patienten landen in dieser Gruppe (nil = ohne Gruppe). Als ID gehalten, damit eine
    /// inzwischen gelöschte Gruppe nicht mehr angefasst wird.
    @State private var zielGruppeID: PersistentIdentifier?
    @State private var lageBearbeiten = false
    @State private var gruppenVerwalten = false
    @State private var verschiebeKandidat: Patient?
    @State private var loeschKandidat: Patient?

    var body: some View {
        List {
            Section {
                kopf
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: Theme.Abstand.s, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if einsatz.patienten.isEmpty {
                Section {
                    ContentUnavailableView(
                        "Noch kein Patient",
                        systemImage: "person.fill.questionmark",
                        description: Text("„+ Patient“ legt Patient 1 an und öffnet sofort den Sprech-Bildschirm.")
                    )
                }
            } else if abschnitte.isEmpty {
                Section {
                    ContentUnavailableView.search(text: suche)
                }
            } else {
                ForEach(abschnitte) { abschnitt in
                    Section {
                        ForEach(abschnitt.patienten) { patient in
                            zeile(patient)
                        }
                    } header: {
                        HStack {
                            Text(abschnitt.titel)
                            Spacer()
                            Text("\(abschnitt.patienten.count)")
                                .monospacedDigit()
                        }
                        .font(.subheadline.weight(.bold))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $suche, prompt: "Nummer, Notiz, Gruppe, Gesagtes")
        .navigationTitle("Einsatz")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { werkzeuge }
        .safeAreaInset(edge: .bottom, spacing: 0) { fussleiste }
        .sheet(isPresented: $lageBearbeiten) {
            NavigationStack {
                LageEingabe(
                    titel: String(localized: "Lage ändern"),
                    anfang: einsatz.lage,
                    fertigTitel: String(localized: "Speichern"),
                    ueberspringbar: false
                ) { neu in
                    einsatz.lage = neu
                    lageBearbeiten = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { lageBearbeiten = false }
                    }
                }
            }
        }
        .sheet(isPresented: $gruppenVerwalten) {
            GruppenVerwaltung(einsatz: einsatz)
        }
        .confirmationDialog(
            "Patient verschieben",
            isPresented: Binding(get: { verschiebeKandidat != nil }, set: { if !$0 { verschiebeKandidat = nil } }),
            titleVisibility: .visible,
            presenting: verschiebeKandidat
        ) { patient in
            ForEach(einsatz.gruppenSortiert) { gruppe in
                Button(gruppe.name) { verschiebe(patient, nach: gruppe) }
            }
            Button("Ohne Gruppe") { verschiebe(patient, nach: nil) }
            Button("Abbrechen", role: .cancel) {}
        } message: { patient in
            Text("Patient \(patient.nummer) – wohin?")
        }
        .confirmationDialog(
            "Patient löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            titleVisibility: .visible,
            presenting: loeschKandidat
        ) { patient in
            Button("Patient \(patient.nummer) endgültig löschen", role: .destructive) {
                einsatz.loesche(patient, in: kontext)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Verlauf, Notiz und Foto gehen verloren. Die Nummer wird nicht neu vergeben, solange höhere Nummern bestehen.")
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: Theme.Abstand.m) {
            Button {
                lageBearbeiten = true
            } label: {
                HStack(alignment: .top, spacing: Theme.Abstand.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LAGE")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Theme.gedaempft)
                        Text(einsatz.lage.isEmpty ? String(localized: "Noch nicht beschrieben – antippen") : einsatz.lage)
                            .font(.body.weight(einsatz.lage.isEmpty ? .regular : .semibold))
                            .foregroundStyle(einsatz.lage.isEmpty ? Theme.gedaempft : Theme.tinte)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "pencil")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.gedaempft)
                }
                .padding(Theme.Abstand.m)
                .frame(maxWidth: .infinity, minHeight: Theme.nebenZiel, alignment: .leading)
                .background(Theme.flaeche, in: RoundedRectangle(cornerRadius: Theme.ecke, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lage: \(einsatz.lage.isEmpty ? String(localized: "nicht beschrieben") : einsatz.lage)")
            .accessibilityHint("Lage ändern")

            ZaehlerLeiste(
                anzahl: Dictionary(uniqueKeysWithValues: Kategorie.anzeigeReihenfolge.map { ($0, einsatz.anzahl($0)) }),
                offen: einsatz.anzahlOffen,
                filter: $filter
            )

            Picker("Ordnung", selection: $ordnung) {
                ForEach(Ordnung.allCases) { o in
                    Text(o.titel).tag(o)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Zeile

    private func zeile(_ patient: Patient) -> some View {
        Button {
            navigator.oeffne(.detail(einsatz, patient))
        } label: {
            PatientZeile(patient: patient, zeigeGruppe: ordnung == .kategorie)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                navigator.oeffne(.sichtung(einsatz, patient))
            } label: {
                Label("Sichtung", systemImage: "mic.fill")
            }
            .tint(Theme.aufnahme)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                loeschKandidat = patient
            } label: {
                Label("Löschen", systemImage: "trash")
            }
            .tint(.gray)
            Button {
                verschiebeKandidat = patient
            } label: {
                Label("Verschieben", systemImage: "folder")
            }
            .tint(.indigo)
        }
        .contextMenu {
            Button {
                navigator.oeffne(.sichtung(einsatz, patient))
            } label: {
                Label("Sichtung fortsetzen", systemImage: "mic")
            }
            Button {
                navigator.oeffne(.detail(einsatz, patient))
            } label: {
                Label("Details, Notiz, Foto", systemImage: "person.text.rectangle")
            }
            Menu {
                ForEach(einsatz.gruppenSortiert) { gruppe in
                    Button {
                        verschiebe(patient, nach: gruppe)
                    } label: {
                        if patient.gruppe?.persistentModelID == gruppe.persistentModelID {
                            Label(gruppe.name, systemImage: "checkmark")
                        } else {
                            Text(gruppe.name)
                        }
                    }
                }
                Button {
                    verschiebe(patient, nach: nil)
                } label: {
                    if patient.gruppe == nil {
                        Label("Ohne Gruppe", systemImage: "checkmark")
                    } else {
                        Text("Ohne Gruppe")
                    }
                }
            } label: {
                Label("Verschieben nach", systemImage: "folder")
            }
            Divider()
            Button(role: .destructive) {
                loeschKandidat = patient
            } label: {
                Label("Löschen …", systemImage: "trash")
            }
        }
    }

    // MARK: Fußleiste + Werkzeuge

    private var fussleiste: some View {
        VStack(spacing: Theme.Abstand.s) {
            if !einsatz.gruppen.isEmpty {
                Menu {
                    Picker("Neue Patienten in", selection: $zielGruppeID) {
                        Text("Ohne Gruppe").tag(PersistentIdentifier?.none)
                        ForEach(einsatz.gruppenSortiert) { gruppe in
                            Text(gruppe.name).tag(PersistentIdentifier?.some(gruppe.persistentModelID))
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Neue Patienten in:")
                            .foregroundStyle(Theme.gedaempft)
                        Text(zielGruppe?.name ?? String(localized: "Ohne Gruppe"))
                            .fontWeight(.bold)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.bold))
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.tinte)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
            }

            Button {
                let patient = einsatz.neuerPatient(gruppe: zielGruppe, in: kontext)
                navigator.oeffne(.sichtung(einsatz, patient))
            } label: {
                Label("Patient \(einsatz.naechsteNummer)", systemImage: "plus")
                    .font(.system(.title2, design: .rounded, weight: .heavy))
            }
            .buttonStyle(HauptKnopfStil(minHoehe: 76))
            .accessibilityLabel("Neuer Patient, Nummer \(einsatz.naechsteNummer)")
            .accessibilityHint("Legt den Patienten an und öffnet den Sprech-Bildschirm")
        }
        .padding(.horizontal, Theme.Abstand.l)
        .padding(.top, Theme.Abstand.s)
        .padding(.bottom, Theme.Abstand.s)
        .background(.bar)
        .sensoryFeedback(.impact(weight: .medium), trigger: einsatz.patienten.count)
    }

    @ToolbarContentBuilder private var werkzeuge: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text("Einsatz")
                    .font(.headline)
                Text(app.regelwerk(fuer: einsatz)?.name ?? einsatz.regelwerkID)
                    .font(.caption)
                    .foregroundStyle(Theme.gedaempft)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    gruppenVerwalten = true
                } label: {
                    Label("Gruppen verwalten", systemImage: "folder.badge.gearshape")
                }
                Button {
                    lageBearbeiten = true
                } label: {
                    Label("Lage ändern", systemImage: "pencil")
                }
            } label: {
                Label("Mehr", systemImage: "ellipsis.circle")
            }
        }
    }

    // MARK: Daten

    private var zielGruppe: Gruppe? {
        guard let zielGruppeID else { return nil }
        return einsatz.gruppen.first { $0.persistentModelID == zielGruppeID }
    }

    private struct Abschnitt: Identifiable {
        var id: String
        var titel: String
        var patienten: [Patient]
    }

    private var gefiltert: [Patient] {
        let begriff = suche.trimmingCharacters(in: .whitespaces)
        return einsatz.patienten
            .filter { patient in
                switch filter {
                case .alle: true
                case .offen: patient.istOffen
                case .kategorie(let k): patient.sichereKategorie == k
                }
            }
            .filter { begriff.isEmpty || trifft(patient: $0, begriff: begriff) }
            // Neueste zuerst: zu den letzten Patienten kehrt man am häufigsten zurück.
            .sorted { $0.nummer > $1.nummer }
    }

    private func trifft(patient: Patient, begriff: String) -> Bool {
        if String(patient.nummer) == begriff { return true }
        var heuhaufen = [patient.notiz, patient.gruppe?.name ?? ""]
        if let k = patient.sichereKategorie { heuhaufen.append(k.titel) }
        if patient.istOffen { heuhaufen.append(String(localized: "offen")) }
        heuhaufen.append(contentsOf: VerlaufEintrag.lies(patient.verlaufJSON).map(\.wortlaut))
        return heuhaufen.contains { $0.localizedCaseInsensitiveContains(begriff) }
    }

    private var abschnitte: [Abschnitt] {
        let alle = gefiltert
        var ergebnis: [Abschnitt] = []
        switch ordnung {
        case .gruppe:
            for gruppe in einsatz.gruppenSortiert {
                let teil = alle.filter { $0.gruppe?.persistentModelID == gruppe.persistentModelID }
                ergebnis.append(Abschnitt(id: "g-\(gruppe.id.uuidString)", titel: gruppe.name, patienten: teil))
            }
            let ohne = alle.filter { $0.gruppe == nil }
            ergebnis.append(Abschnitt(
                id: "ohne",
                titel: einsatz.gruppen.isEmpty ? String(localized: "Patienten") : String(localized: "Ohne Gruppe"),
                patienten: ohne
            ))
        case .kategorie:
            for k in Kategorie.anzeigeReihenfolge {
                let teil = alle.filter { $0.sichereKategorie == k }
                ergebnis.append(Abschnitt(id: "k-\(k.rawValue)", titel: k.titel, patienten: teil))
            }
            ergebnis.append(Abschnitt(id: "offen", titel: String(localized: "OFFEN"), patienten: alle.filter(\.istOffen)))
        }
        return ergebnis.filter { !$0.patienten.isEmpty }
    }

    private func verschiebe(_ patient: Patient, nach gruppe: Gruppe?) {
        patient.gruppe = gruppe
        patient.geaendert = Date()
    }
}

/// Eine Zeile der Patientenliste: Nummer in Kategoriefarbe, Kategorie als Wort, Notiz, Uhrzeit.
struct PatientZeile: View {
    let patient: Patient
    var zeigeGruppe = false

    var body: some View {
        HStack(spacing: Theme.Abstand.m) {
            NummernMarke(nummer: patient.nummer, zustand: patient.flaeche)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(kategorieText)
                        .font(.headline)
                    if patient.manuellGesetzt {
                        Image(systemName: "hand.raised.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.gedaempft)
                            .accessibilityLabel("von Hand gesetzt")
                    }
                    if patient.foto != nil {
                        Image(systemName: "camera.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.gedaempft)
                            .accessibilityLabel("mit Foto")
                    }
                }
                if !unterzeile.isEmpty {
                    Text(unterzeile)
                        .font(.subheadline)
                        .foregroundStyle(Theme.gedaempft)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            Text(patient.geaendert, format: .dateTime.hour().minute())
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Theme.gedaempft)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.gedaempft.opacity(0.6))
        }
        .frame(minHeight: Theme.hauptZiel)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(vorlesetext)
    }

    private var kategorieText: String {
        switch patient.flaeche {
        case .sicher(let k, _, _): k.titel
        case .vorlaeufig(let k): String(localized: "Offen · vorläufig \(k.titel)")
        case .leer: String(localized: "Offen · noch nicht gesichtet")
        }
    }

    private var vorlesetext: String {
        let anfang = String(localized: "Patient \(patient.nummer), \(kategorieText)")
        return unterzeile.isEmpty ? anfang : anfang + ", " + unterzeile
    }

    private var unterzeile: String {
        var teile: [String] = []
        if zeigeGruppe, let gruppe = patient.gruppe { teile.append(gruppe.name) }
        let notiz = patient.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notiz.isEmpty { teile.append(notiz) }
        return teile.joined(separator: " · ")
    }
}

// MARK: - Gruppen verwalten

/// Gruppen anlegen, umbenennen, löschen (z. B. „Ablage Nord“, „RTW 3“).
struct GruppenVerwaltung: View {
    @Bindable var einsatz: Einsatz

    @Environment(\.modelContext) private var kontext
    @Environment(\.dismiss) private var schliessen
    @State private var neuerName = ""
    @State private var umbenennen: Gruppe?
    @State private var umbenennenText = ""
    @State private var loeschKandidat: Gruppe?
    @FocusState private var fokus: Bool

    var body: some View {
        NavigationStack {
            List {
                Section("Neue Gruppe") {
                    HStack(spacing: Theme.Abstand.s) {
                        TextField("Name, z. B. Ablage Nord", text: $neuerName)
                            .focused($fokus)
                            .submitLabel(.done)
                            .onSubmit(anlegen)
                            .frame(minHeight: Theme.nebenZiel)
                        Button(action: anlegen) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 34))
                        }
                        .buttonStyle(.plain)
                        .disabled(nameLeer)
                        .opacity(nameLeer ? 0.35 : 1)
                        .accessibilityLabel("Gruppe anlegen")
                    }
                }

                if !einsatz.gruppen.isEmpty {
                    Section("Gruppen") {
                        ForEach(einsatz.gruppenSortiert) { gruppe in
                            Button {
                                umbenennenText = gruppe.name
                                umbenennen = gruppe
                            } label: {
                                HStack {
                                    Text(gruppe.name)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(anzahl(in: gruppe)) Patienten")
                                        .foregroundStyle(Theme.gedaempft)
                                    Image(systemName: "pencil")
                                        .foregroundStyle(Theme.gedaempft)
                                }
                                .frame(minHeight: Theme.nebenZiel)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Umbenennen")
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    loeschKandidat = gruppe
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Gruppen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }
                }
            }
            .alert(
                "Gruppe umbenennen",
                isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } })
            ) {
                TextField("Name", text: $umbenennenText)
                Button("Speichern") {
                    let name = umbenennenText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { umbenennen?.name = name }
                    umbenennen = nil
                }
                Button("Abbrechen", role: .cancel) { umbenennen = nil }
            }
            .confirmationDialog(
                "Gruppe löschen?",
                isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
                titleVisibility: .visible,
                presenting: loeschKandidat
            ) { gruppe in
                Button("„\(gruppe.name)“ löschen", role: .destructive) {
                    einsatz.loesche(gruppe, in: kontext)
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text("Die Patienten bleiben erhalten und stehen danach unter „Ohne Gruppe“.")
            }
        }
    }

    private var nameLeer: Bool { neuerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func anlegen() {
        guard !nameLeer else { return }
        einsatz.neueGruppe(name: neuerName.trimmingCharacters(in: .whitespacesAndNewlines), in: kontext)
        neuerName = ""
        fokus = true
    }

    private func anzahl(in gruppe: Gruppe) -> Int {
        einsatz.patienten.filter { $0.gruppe?.persistentModelID == gruppe.persistentModelID }.count
    }
}

#if DEBUG
#Preview("Einsatz") {
    NavigationStack {
        EinsatzView(einsatz: Vorschau.einsatz)
    }
    .vorschauUmgebung()
}

#Preview("Einsatz, dunkel") {
    NavigationStack {
        EinsatzView(einsatz: Vorschau.einsatz)
    }
    .vorschauUmgebung()
    .preferredColorScheme(.dark)
}

#Preview("Gruppen") {
    GruppenVerwaltung(einsatz: Vorschau.einsatz)
        .vorschauUmgebung()
}
#endif
