import SwiftUI
import UniformTypeIdentifiers

/// Einstellungen: Modell-Backend, Modelldatei (Import/Download), Modal-Server, Laden & Testen, Vorlesen.
/// Alles Fachliche steckt in `ModellVerwaltung` (App/Platform); diese View zeigt nur deren Zustand.
struct EinstellungenView: View {
    @Environment(AppZustand.self) private var app

    /// Gleicher Schlüssel wie `TriageSitzung.vorlesen` (UserDefaults "vorlesen", Standard: an).
    @AppStorage("vorlesen") private var vorlesen = true

    @State private var importOffen = false
    @State private var modalKey = ""
    @State private var hfToken = ""
    @State private var loeschKandidat: URL?

    var body: some View {
        @Bindable var modelle = app.modelle

        Form {
            backendAbschnitt(modelle)
            statusAbschnitt(modelle)
            geraetAbschnitt(modelle)

            // Modal-Server
            Section {
                TextField("https://…modal.run", text: $modelle.modalBasisURL)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                TextField("Modellname", text: $modelle.modalModell)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                Toggle("Audio mitschicken", isOn: $modelle.modalAudio)
                    .frame(minHeight: 44)
                HStack(spacing: Theme.Abstand.s) {
                    SecureField(modelle.modalKeyVorhanden ? "Schlüssel gespeichert – neu eingeben zum Ersetzen" : "Modal-Key", text: $modalKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 44)
                    Button("Speichern") {
                        modelle.modalKeySetzen(modalKey)
                        modalKey = ""
                    }
                    .buttonStyle(.bordered)
                    .disabled(modalKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                zeile(
                    modelle.modalKeyVorhanden ? String(localized: "Modal-Key im Schlüsselbund") : String(localized: "Kein Modal-Key gespeichert"),
                    symbol: modelle.modalKeyVorhanden ? "checkmark.circle.fill" : "xmark.circle"
                )
            } header: {
                Text("Modal-Server")
            } footer: {
                Text("Nur nötig, wenn oben „Modal-Server“ gewählt ist. Braucht Netz – im Einsatz nicht verlässlich.")
            }

            // Test
            Section {
                Button {
                    Task { await modelle.initialisierenUndTesten() }
                } label: {
                    Label("Modell laden & testen", systemImage: "stopwatch")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: Theme.nebenZiel)
                }
                .disabled(modelle.beschaeftigt)

                if let ladezeit = modelle.ladezeit {
                    LabeledContent("Ladezeit", value: ModellVerwaltung.sekunden(ladezeit))
                }
                if let antwortzeit = modelle.antwortzeit {
                    LabeledContent("Antwortzeit", value: ModellVerwaltung.sekunden(antwortzeit))
                }
                if let rechenwerk = modelle.geraetBackend {
                    LabeledContent("Rechnet auf", value: rechenwerk)
                }
                if let hoert = modelle.geraetHoertAudio {
                    LabeledContent("Versteht Audio direkt", value: hoert ? String(localized: "ja") : String(localized: "nein"))
                }
                if let antwort = modelle.testAntwort {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Antwort des Modells")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.gedaempft)
                        Text(antwort)
                            .font(.footnote.monospaced())
                            .lineLimit(8)
                            .textSelection(.enabled)
                    }
                }
            } header: {
                Text("Test")
            } footer: {
                Text("Lädt das gewählte Modell und stellt eine kurze Probefrage. Die Zeiten zeigen, wie lange du im Einsatz auf eine Antwort wartest.")
            }

            // Vorlesen
            Section {
                Toggle(isOn: $vorlesen) {
                    Label("Rückfragen vorlesen", systemImage: "speaker.wave.2.fill")
                }
                .frame(minHeight: 44)
            } header: {
                Text("Sprache")
            } footer: {
                Text("Die App spricht ihre Rückfragen laut aus. Im Sprech-Bildschirm jederzeit über den Lautsprecher oben umschaltbar.")
            }

            if !app.regelwerkFehler.isEmpty {
                Section("Regelwerke mit Fehlern") {
                    ForEach(app.regelwerkFehler.keys.sorted(), id: \.self) { datei in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(datei)
                                .font(.headline)
                            Text(app.regelwerkFehler[datei] ?? "")
                                .font(.footnote)
                                .foregroundStyle(Theme.gedaempft)
                        }
                    }
                }
            }
        }
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { modelle.aktualisieren() }
        .fileImporter(isPresented: $importOffen, allowedContentTypes: [.data, .item]) { ergebnis in
            // Sicherheitsbereich (security scope) öffnet `importieren(von:)` selbst.
            if case .success(let url) = ergebnis {
                Task { await modelle.importieren(von: url) }
            }
        }
        .confirmationDialog(
            "Modelldatei löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            titleVisibility: .visible,
            presenting: loeschKandidat
        ) { url in
            Button("\(url.lastPathComponent) löschen", role: .destructive) { modelle.loeschen(url) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Gibt mehrere GB frei. Danach muss das Modell neu importiert oder geladen werden.")
        }
    }

    // MARK: Abschnitte

    private func backendAbschnitt(_ modelle: ModellVerwaltung) -> some View {
        Section {
            ForEach(ModellBackend.allCases) { backend in
                Button {
                    modelle.backend = backend
                } label: {
                    HStack(spacing: Theme.Abstand.m) {
                        Image(systemName: symbol(backend))
                            .font(.title3)
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(backend.anzeigename)
                                .font(.headline)
                            Text(erklaerung(backend))
                                .font(.footnote)
                                .foregroundStyle(Theme.gedaempft)
                        }
                        Spacer()
                        Image(systemName: modelle.backend == backend ? "largecircle.fill.circle" : "circle")
                            .font(.title3)
                    }
                    .foregroundStyle(Theme.tinte)
                    .frame(minHeight: Theme.nebenZiel)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(modelle.backend == backend ? .isSelected : [])
            }
        } header: {
            Text("Modell")
        }
    }

    /// Was gerade passiert, Fortschritt, Fehler – immer sichtbar direkt unter der Auswahl.
    private func statusAbschnitt(_ modelle: ModellVerwaltung) -> some View {
        Section {
            if let taetigkeit = modelle.taetigkeit {
                VStack(alignment: .leading, spacing: Theme.Abstand.s) {
                    HStack(spacing: Theme.Abstand.m) {
                        ProgressView()
                        Text(taetigkeit)
                            .font(.headline)
                    }
                    if let fortschritt = modelle.fortschritt {
                        ProgressView(value: fortschritt)
                        Text(fortschritt.formatted(.percent.precision(.fractionLength(0))))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Theme.gedaempft)
                    }
                    Button("Abbrechen", role: .cancel) { modelle.abbrechen() }
                        .buttonStyle(.bordered)
                }
            } else if let fehler = modelle.fehler {
                Label(fehler, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
            } else {
                zeile(modelle.statusText, symbol: "info.circle")
            }
        } header: {
            Text("Status")
        }
    }

    private func geraetAbschnitt(_ modelle: ModellVerwaltung) -> some View {
        Section {
            if modelle.modellDateien.isEmpty {
                zeile(String(localized: "Keine Modelldatei auf dem Gerät"), symbol: "xmark.circle")
            }
            ForEach(modelle.modellDateien, id: \.self) { datei in
                Button {
                    modelle.gewaehlteDatei = datei
                } label: {
                    HStack(spacing: Theme.Abstand.m) {
                        Image(systemName: modelle.gewaehlteDatei == datei ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(datei.lastPathComponent)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            if modelle.gewaehlteDatei == datei, let groesse = modelle.modellGroesse {
                                Text(ModellVerwaltung.groesse(groesse))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(Theme.gedaempft)
                            }
                        }
                        Spacer()
                    }
                    .foregroundStyle(Theme.tinte)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        loeschKandidat = datei
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                }
            }
            if let frei = modelle.speicherFrei {
                LabeledContent("Freier Speicher", value: ModellVerwaltung.groesse(frei))
            }

            Button {
                importOffen = true
            } label: {
                Label("Modelldatei importieren …", systemImage: "square.and.arrow.down")
                    .frame(minHeight: 44)
            }
            .disabled(modelle.beschaeftigt)

            HStack(spacing: Theme.Abstand.s) {
                SecureField(modelle.hfTokenVorhanden ? "Token gespeichert – neu eingeben zum Ersetzen" : "Hugging-Face-Token", text: $hfToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 44)
                Button("Speichern") {
                    modelle.hfTokenSetzen(hfToken)
                    hfToken = ""
                }
                .buttonStyle(.bordered)
                .disabled(hfToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Button {
                Task { await modelle.herunterladen() }
            } label: {
                Label("Von Hugging Face herunterladen (ca. \(ModellVerwaltung.groesse(ModellVerwaltung.erwarteteGroesse)))", systemImage: "icloud.and.arrow.down")
                    .frame(minHeight: 44)
            }
            .disabled(modelle.beschaeftigt || !modelle.hfTokenVorhanden)
        } header: {
            Text("Modell auf dem Gerät")
        } footer: {
            Text("Import: Datei (.litertlm) aus „Dateien“ in die App kopieren. Download: braucht WLAN, einen Hugging-Face-Token und die akzeptierte Lizenz auf der Modellseite. App dabei offen lassen. Danach läuft alles ohne Netz.")
        }
    }

    // MARK: Helfer

    private func zeile(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .frame(minHeight: 44)
    }

    private func symbol(_ backend: ModellBackend) -> String {
        switch backend {
        case .geraet: "iphone"
        case .modal: "cloud"
        case .attrappe: "theatermasks"
        }
    }

    private func erklaerung(_ backend: ModellBackend) -> String {
        switch backend {
        case .geraet: String(localized: "Offline. Braucht die Modelldatei auf dem iPhone.")
        case .modal: String(localized: "Über das Netz. Braucht Adresse und Schlüssel.")
        case .attrappe: String(localized: "Feste Antworten zum Ausprobieren der Oberfläche – keine echte Sichtung.")
        }
    }
}

#if DEBUG
#Preview("Einstellungen") {
    NavigationStack {
        EinstellungenView()
    }
    .vorschauUmgebung()
}
#endif
