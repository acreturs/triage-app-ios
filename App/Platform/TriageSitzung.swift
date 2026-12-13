import AVFoundation
import Foundation
import Observation
import SwiftData
import TriageCore

/// Controller für den Sprech-Bildschirm eines Patienten (VERTRAG mit App/UI).
///
/// Ablauf pro Äußerung: Aufnahme (+ paralleles On-Device-Transkript) → `KernAblauf.verarbeite` (Extraktion,
/// Prüfungen, Gegencheck, Protokoll, Rückfrage)
/// → ggf. Übersetzung der Rückfrage → Patient speichern → Rückfrage vorlesen.
@MainActor @Observable
final class TriageSitzung {
    enum Phase: Equatable { case bereit, nimmtAuf, denkt, uebersetzt, fehler(String) }

    private(set) var phase: Phase = .bereit
    private(set) var verlauf: [Gespraechsschritt] = []
    private(set) var bewertung: Bewertung? = nil
    private(set) var pruefung: [PruefEintrag] = []
    /// Ablaufspur der letzten Äußerung (Modellaufrufe, Prüfungen, Fragewahl) – zum Nachvollziehen.
    private(set) var letzteSpur: KernSpur? = nil
    /// 0…1 während der Aufnahme.
    private(set) var pegel: Float = 0
    /// Dauer der letzten Aufnahme in Sekunden.
    private(set) var letzteDauer: TimeInterval? = nil
    /// Dauer der letzten Modellrunde (Modell + Übersetzung) in Sekunden – für Messungen.
    private(set) var letzteAntwortzeit: TimeInterval? = nil
    /// Rückfragen laut vorlesen (in der erkannten Sprache).
    var vorlesen: Bool {
        didSet {
            UserDefaults.standard.set(vorlesen, forKey: "vorlesen")
            if !vorlesen { sprachausgabe.stoppen() }
        }
    }

    @ObservationIgnored let patient: Patient
    @ObservationIgnored let einsatz: Einsatz
    @ObservationIgnored let regelwerk: Regelwerk
    @ObservationIgnored let modell: any TriageModel
    @ObservationIgnored private var stand: Stand
    @ObservationIgnored private let aufnahme = AudioAufnahme()
    @ObservationIgnored private let transkription = Transkription()
    @ObservationIgnored private let sprachausgabe = Sprachausgabe()
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var transkriptAktiv = false

    init(patient: Patient, einsatz: Einsatz, regelwerk: Regelwerk, modell: any TriageModel) {
        self.patient = patient
        self.einsatz = einsatz
        self.regelwerk = regelwerk
        self.modell = modell
        self.vorlesen = UserDefaults.standard.object(forKey: "vorlesen") as? Bool ?? true
        self.stand = (try? JSONDecoder().decode(Stand.self, from: patient.standJSON)) ?? Stand()
        self.verlauf = (try? JSONDecoder().decode([Gespraechsschritt].self, from: patient.verlaufJSON)) ?? []
        // Bewertung aus dem gespeicherten Stand neu berechnen (ohne Modell), damit Frage/Checkliste sofort stimmen.
        if !verlauf.isEmpty {
            bewertung = KernAblauf.bewertung(stand: stand, regelwerk: regelwerk, sprache: patient.sprache,
                                             parameter: KernParameter.fuer(regelwerk: regelwerk))
        }
    }

    // MARK: Aufnahme

    func aufnahmeStarten() {
        switch phase {
        case .bereit, .fehler: break
        default: return
        }
        sprachausgabe.stoppen()
        phase = .nimmtAuf
        pegel = 0
        startTask = Task { [weak self] in
            guard let self else { return }
            guard await AudioAufnahme.mikrofonErlaubt() else {
                self.phase = .fehler("Kein Zugriff auf das Mikrofon. Bitte in Einstellungen › Datenschutz › Mikrofon erlauben.")
                return
            }
            // Spracherkennung ist optional: ohne Erlaubnis gibt es eben kein unabhängiges Transkript.
            let spracheOK = await Transkription.erlaubt()
            guard self.phase == .nimmtAuf else { return } // inzwischen abgebrochen

            self.transkriptAktiv = spracheOK && self.transkription.starten(sprache: self.patient.sprache)
            let transkription = self.transkription
            let mitTranskript = self.transkriptAktiv
            if mitTranskript {
                self.aufnahme.pufferWeitergabe = { puffer in transkription.anhaengen(puffer) }
            } else {
                self.aufnahme.pufferWeitergabe = nil
            }
            self.aufnahme.pegelBeiAenderung = { [weak self] wert in
                Task { @MainActor in
                    guard let self, self.phase == .nimmtAuf else { return }
                    self.pegel = wert
                }
            }
            do {
                try self.aufnahme.starten()
            } catch {
                self.transkription.abbrechen()
                self.phase = .fehler("Aufnahme nicht möglich: \(error.localizedDescription)")
            }
        }
    }

    func aufnahmeBeenden() async {
        guard phase == .nimmtAuf else { return }
        await startTask?.value   // falls die Berechtigungsabfrage noch läuft
        guard phase == .nimmtAuf else { return }

        let (wav, dauer) = aufnahme.beenden()
        aufnahme.pegelBeiAenderung = nil
        aufnahme.pufferWeitergabe = nil
        pegel = 0
        letzteDauer = dauer
        phase = .denkt

        var transkript: String? = nil
        let liveSprache = Lokalisiert.sprachcode(Transkription.locale(fuer: patient.sprache).identifier) ?? "de"
        if transkriptAktiv { transkript = await transkription.beenden() }
        transkriptAktiv = false

        guard dauer >= 0.3 else {
            phase = .fehler("Aufnahme zu kurz – Knopf gedrückt halten, während du sprichst.")
            return
        }

        // Sprache automatisch: beim neuen Patienten, wenn nichts verstanden wurde oder der Text nicht zur
        // angenommenen Sprache passt, die Aufnahme mit den offline verfügbaren Sprachen neu erkennen.
        let passtNicht = transkript.flatMap { Spracherkennung.textSprache($0) }.map { $0.0 != liveSprache } ?? false
        if patient.sprache == nil || transkript == nil || passtNicht {
            var kandidaten = [liveSprache]
            if let g = Locale.current.language.languageCode?.identifier { kandidaten.append(g) }
            kandidaten += Spracherkennung.hinterlegt
            if let wahl = await Transkription.besteSprache(wav: wav, kandidaten: kandidaten) {
                transkript = wahl.text
                patient.sprache = wahl.sprache
            }
        }

        // Erst laden, dann steht fest, ob das Modell wirklich Audio verarbeiten kann (LiteRT: Fallback ohne Audio).
        do {
            try await modell.vorbereiten()
        } catch {
            phase = .fehler("Modell nicht bereit: \(error.localizedDescription)")
            return
        }

        if modell.hoertAudio {
            // Modell hört selbst; das Apple-Transkript dient nur als unabhängige Prüfgrundlage für die Zitate.
            await verarbeiten(gesagt: nil, audio: wav, unabhaengig: transkript)
        } else if let transkript {
            await verarbeiten(gesagt: transkript, audio: nil, unabhaengig: nil)
        } else {
            phase = .fehler("Nichts verstanden (keine Spracherkennung auf dem Gerät für diese Sprache). Bitte tippen oder wiederholen.")
        }
    }

    /// Getippter Text statt Sprache.
    func sende(text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        switch phase {
        case .bereit, .fehler: break
        default: return
        }
        sprachausgabe.stoppen()
        phase = .denkt
        await verarbeiten(gesagt: t, audio: nil, unabhaengig: nil)
    }

    // MARK: Kern

    /// Eine Äußerung mit der Methode „kern“ (Nachtlauf 12./13.12.2026) verarbeiten: Extraktion mit Zitaten →
    /// Prüfungen im Code → Gegencheck-Fragen ans Modell → Protokoll im Code → Rückfrage nach Nutzen.
    /// Mehrere Modellaufrufe pro Äußerung (Extraktion + je ein Gegencheck pro beruhigendem/alarmierendem Befund).
    private func verarbeiten(gesagt: String?, audio: Data?, unabhaengig: String?) async {
        let uhr = ContinuousClock()
        let beginn = uhr.now
        phase = .denkt

        // Text zuerst: Was gesagt wurde (Transkript). Nur ohne Text hört das Modell das Audio (dann ohne Zitatprüfung).
        let text = [gesagt, unabhaengig].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        let audioFuerModell = text.isEmpty ? audio : nil
        if !text.isEmpty { patient.sprache = Spracherkennung.erkenne(text, vorher: patient.sprache) }

        let modell = self.modell
        var ergebnis: (stand: Stand, bewertung: Bewertung, schritt: Gespraechsschritt, pruefung: [PruefEintrag], spur: KernSpur)
        do {
            ergebnis = try await KernAblauf.verarbeite(
                text: text, stand: stand, regelwerk: regelwerk, sprache: patient.sprache,
                parameter: KernParameter.fuer(regelwerk: regelwerk)
            ) { system, user, schema in
                try await modell.antworte(system: system, user: user, audioWAV: audioFuerModell, jsonSchema: schema)
            }
        } catch {
            phase = .fehler("Modell: \(error.localizedDescription)")
            return
        }
        ergebnis.schritt.sprache = patient.sprache

        // Rückfrage ohne hinterlegte Übersetzung → vom Modell übersetzen lassen
        if ergebnis.bewertung.brauchtUebersetzung, let deutsch = ergebnis.bewertung.frageDeutsch {
            let ziel = patient.sprache ?? "de"
            if Lokalisiert.sprachcode(ziel) == "de" {
                ergebnis.bewertung.frage = deutsch
            } else {
                phase = .uebersetzt
                let prompt = TriageAblauf.uebersetzungsPrompt(frage: deutsch, zielsprache: ziel)
                if let uebersetzt = try? await modell.antworte(system: prompt.system, user: prompt.user,
                                                               audioWAV: nil, jsonSchema: nil) {
                    let sauber = Self.bereinigeUebersetzung(uebersetzt)
                    ergebnis.bewertung.frage = sauber.isEmpty ? deutsch : sauber
                } else {
                    ergebnis.bewertung.frage = deutsch // lieber Deutsch als gar nichts
                }
                ergebnis.schritt.appFrage = ergebnis.bewertung.frage
            }
        }

        stand = ergebnis.stand
        bewertung = ergebnis.bewertung
        pruefung = ergebnis.pruefung
        letzteSpur = ergebnis.spur
        verlauf.append(ergebnis.schritt)
        letzteAntwortzeit = ModellVerwaltung.alsSekunden(uhr.now - beginn)
        speichern()
        phase = .bereit

        if vorlesen, let frage = ergebnis.bewertung.frage ?? ergebnis.bewertung.frageDeutsch,
           ergebnis.bewertung.kategorie == nil {
            sprachausgabe.sprechen(frage, sprache: ergebnis.bewertung.frage != nil ? patient.sprache : "de")
        }
    }

    private static func bereinigeUebersetzung(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ersteZeile = t.split(separator: "\n").first { t = String(ersteZeile) }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: "\"„“”'` ").union(.whitespaces))
    }

    // MARK: Übersteuerung / Zurücksetzen

    /// Manuelle Übersteuerung der Kategorie (nil = wieder der App überlassen).
    func kategorieSetzen(_ k: Kategorie?) {
        if let k {
            patient.kategorie = k.rawValue
            patient.manuellGesetzt = true
        } else {
            patient.manuellGesetzt = false
            patient.kategorie = bewertung?.kategorie?.rawValue
        }
        patient.geaendert = Date()
        try? patient.modelContext?.save()
    }

    /// Stand und Verlauf des Patienten leeren (Neustart der Sichtung).
    func zuruecksetzen() {
        startTask?.cancel()
        if aufnahme.laeuft { aufnahme.beenden() }
        transkription.abbrechen()
        transkriptAktiv = false
        sprachausgabe.stoppen()
        stand = Stand()
        verlauf = []
        bewertung = nil
        pruefung = []
        pegel = 0
        letzteDauer = nil
        letzteAntwortzeit = nil
        patient.standJSON = Data("{}".utf8)
        patient.verlaufJSON = Data("[]".utf8)
        patient.kategorie = nil
        patient.vorlaeufig = Kategorie.rot.rawValue
        patient.manuellGesetzt = false
        patient.sprache = nil
        patient.geaendert = Date()
        try? patient.modelContext?.save()
        phase = .bereit
    }

    // MARK: Speichern

    private func speichern() {
        let enc = JSONEncoder()
        if let d = try? enc.encode(stand) { patient.standJSON = d }
        if let d = try? enc.encode(verlauf) { patient.verlaufJSON = d }
        if !patient.manuellGesetzt {
            patient.kategorie = bewertung?.kategorie?.rawValue
        }
        if let b = bewertung { patient.vorlaeufig = b.vorlaeufig.rawValue }
        patient.geaendert = Date()
        do {
            try patient.modelContext?.save()
        } catch {
            print("Speichern fehlgeschlagen: \(error)")
        }
    }
}
