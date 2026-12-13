import Foundation
import SwiftData
import SwiftUI
import TriageCore

// Anbindung der Oberfläche an TriageCore / App/Platform: Anzeige-Eigenschaften der Kategorie,
// Anzeige-Typen für Verlauf/Checkliste/Sprech-Bildschirm, SwiftData-Helfer, Navigation.
// Die Views arbeiten nur mit den Anzeige-Typen von hier. Abgleich mit den echten Signaturen: App/UI/ANNAHMEN.md

// MARK: - Kategorie (Anzeige)

extension Kategorie {
    /// Reihenfolge überall in der Oberfläche: dringendste zuerst.
    static let anzeigeReihenfolge: [Kategorie] = [.rot, .gelb, .gruen, .schwarz]

    /// Aus dem gespeicherten Kürzel (`Patient.kategorie`, `Patient.vorlaeufig`); nil bei nil/unbekannt.
    init?(code: String?) {
        guard let code, let k = Kategorie(rawValue: code) else { return nil }
        self = k
    }

    /// Großes Wort auf der Farbfläche – Farbe ist nie die einzige Information.
    var titel: String {
        switch self {
        case .rot: String(localized: "ROT")
        case .gelb: String(localized: "GELB")
        case .gruen: String(localized: "GRÜN")
        case .schwarz: String(localized: "SCHWARZ")
        }
    }

    var untertitel: String {
        switch self {
        case .rot: String(localized: "Sofort behandeln")
        case .gelb: String(localized: "Dringend, kann kurz warten")
        case .gruen: String(localized: "Leicht verletzt, gehfähig")
        case .schwarz: String(localized: "Keine Atmung – ohne Lebenszeichen")
        }
    }

    /// Flächenfarbe.
    var farbe: Color {
        switch self {
        case .rot: Theme.rot
        case .gelb: Theme.gelb
        case .gruen: Theme.gruen
        case .schwarz: Theme.schwarz
        }
    }

    /// Schriftfarbe auf der Flächenfarbe (Kontrast ≥ 4.5:1).
    var schrift: Color {
        switch self {
        case .gelb: .black
        case .rot, .gruen, .schwarz: .white
        }
    }

    /// Zweite, farbunabhängige Kodierung (Form).
    var symbol: String {
        switch self {
        case .rot: "exclamationmark.triangle.fill"
        case .gelb: "clock.fill"
        case .gruen: "figure.walk"
        case .schwarz: "xmark.circle.fill"
        }
    }
}

// MARK: - Verlauf (Anzeige)

/// Ein Gesprächsschritt für die Chat-Ansicht: was gehört wurde und was die App geantwortet hat.
struct VerlaufEintrag: Identifiable, Equatable {
    var id: UUID
    var zeit: Date
    /// Wortlaut, wie er verstanden wurde (Originalsprache).
    var wortlaut: String
    /// Erkannte Sprache (z. B. "en").
    var sprache: String?
    /// Rückfrage der App nach diesem Schritt.
    var appFrage: String?
    /// Sichere Kategorie nach diesem Schritt.
    var kategorie: Kategorie?
    /// Vorläufige Kategorie nach diesem Schritt (nur gezeigt, solange `kategorie` fehlt).
    var vorlaeufig: Kategorie
    /// Lesbare Namen der Punkte, deren Zitat die Belegprüfung verworfen hat.
    var verworfen: [String] = []

    init(_ schritt: Gespraechsschritt, regelwerk: Regelwerk? = nil) {
        id = schritt.id
        zeit = schritt.zeit
        wortlaut = schritt.wortlaut
        sprache = schritt.sprache
        appFrage = schritt.appFrage
        kategorie = schritt.kategorie
        vorlaeufig = schritt.vorlaeufig
        verworfen = schritt.verworfen.map { regelwerk?.punkte[$0]?.text ?? $0 }
    }

    /// Liest `Patient.verlaufJSON` (so, wie `TriageSitzung.speichern()` es schreibt).
    static func lies(_ daten: Data, regelwerk: Regelwerk? = nil) -> [VerlaufEintrag] {
        let schritte = (try? JSONDecoder().decode([Gespraechsschritt].self, from: daten)) ?? []
        return schritte.map { VerlaufEintrag($0, regelwerk: regelwerk) }
    }
}

// MARK: - Checkliste (Anzeige)

/// Eine Zeile der Checkliste: ein Punkt des Regelwerks, ggf. mit Wert und Zitat.
struct ChecklistenZeile: Identifiable, Equatable {
    /// Punkt-Schlüssel im Regelwerk, z. B. "atemfrequenz".
    var id: String
    /// Lesbarer Text, z. B. "Atemfrequenz pro Minute".
    var text: String
    /// Bestätigter Wert, lesbar ("ja", "34"). `nil` = noch offen.
    var wert: String?
    /// Wörtliches Zitat, aus dem der Wert stammt.
    var zitat: String?
    /// Nach diesem Punkt fragt die App gerade.
    var dran: Bool = false

    var erledigt: Bool { wert != nil }

    /// Checkliste aus dem gespeicherten `Stand` (Patient.standJSON) in der Reihenfolge des Regelwerks.
    /// Ohne Regelwerk: nur die bestätigten Punkte, alphabetisch.
    static func aus(standJSON: Data, regelwerk: Regelwerk?, naechsterPunkt: String? = nil) -> [ChecklistenZeile] {
        let stand = (try? JSONDecoder().decode(Stand.self, from: standJSON)) ?? Stand()
        let schluessel = regelwerk?.reihenfolge ?? stand.werte.keys.sorted()
        return schluessel.map { punkt in
            ChecklistenZeile(
                id: punkt,
                text: regelwerk?.punkte[punkt]?.text ?? punkt,
                wert: stand.werte[punkt]?.anzeige,
                zitat: stand.zitate[punkt],
                dran: punkt == naechsterPunkt
            )
        }
    }
}

// MARK: - Zustand des Sprech-Bildschirms

/// Momentaufnahme für `SichtungInhalt`. Die View kennt `TriageSitzung` nicht direkt – so lässt sie sich
/// in Previews mit Beispieldaten in jedem Zustand zeigen.
struct SichtungZustand: Equatable {
    var patientNummer: Int
    var phase: TriageSitzung.Phase = .bereit
    var kategorie: Kategorie?
    var vorlaeufig: Kategorie?
    var manuell: Bool = false
    var fall: String?
    /// Rückfrage auf Deutsch, groß gezeigt.
    var frage: String?
    /// Dieselbe Frage in der Sprache des Gesprächs, falls nicht Deutsch.
    var frageOriginal: String?
    var nachhaken: Bool = false
    var massnahmen: [String] = []
    /// Was die Belegprüfung beim letzten Schritt nicht übernommen hat (lesbar).
    var hinweise: [String] = []
    var checkliste: [ChecklistenZeile] = []
    var verlauf: [VerlaufEintrag] = []
    var pegel: Float = 0
    /// Dauer der letzten Modellrunde in Sekunden.
    var letzteAntwortzeit: TimeInterval?
    var vorlesen: Bool = false

    var hatBegonnen: Bool { !verlauf.isEmpty || kategorie != nil }
    var beschaeftigt: Bool { phase == .denkt || phase == .uebersetzt }
    var nimmtAuf: Bool { phase == .nimmtAuf }
    var fehlertext: String? {
        if case .fehler(let t) = phase { return t }
        return nil
    }

    var flaeche: KategorieFlaeche.Zustand {
        if let kategorie { return .sicher(kategorie, fall: fall, manuell: manuell) }
        if hatBegonnen, let vorlaeufig { return .vorlaeufig(vorlaeufig) }
        return .leer
    }
}

extension SichtungZustand {
    /// Liest den aktuellen Zustand aus Sitzung + Patient.
    @MainActor
    init(sitzung: TriageSitzung, patient: Patient, regelwerk: Regelwerk) {
        let b = sitzung.bewertung
        self.init(patientNummer: patient.nummer)
        phase = sitzung.phase
        manuell = patient.manuellGesetzt
        // Von Hand gesetzt gewinnt immer (steht in Patient.kategorie); sonst die Bewertung der Sitzung.
        kategorie = patient.manuellGesetzt ? patient.sichereKategorie : (b?.kategorie ?? patient.sichereKategorie)
        vorlaeufig = b?.vorlaeufig ?? patient.vorlaeufigeKategorie
        fall = b?.fall
        if kategorie == nil, let b {
            // `frage` = Zielsprache (kann fehlen), `frageDeutsch` = deutsche Fassung.
            // Groß in der Sprache, in der gesprochen wurde (der Helfer spricht sie); deutsche Fassung klein darunter.
            frage = b.frage ?? b.frageDeutsch
            if let original = b.frage, let deutsch = b.frageDeutsch, original != deutsch {
                frageOriginal = deutsch
            }
            nachhaken = b.nachhaken
        }
        massnahmen = b?.massnahmen ?? []
        // PruefEintrag.ergebnis: "ok" | "verworfen" | "hinweis" | "fehler" – alles außer "ok" zeigen.
        hinweise = sitzung.pruefung
            .filter { $0.ergebnis != "ok" }
            .map { eintrag in
                let name = regelwerk.punkte[eintrag.punkt]?.text ?? eintrag.punkt
                return eintrag.detail.isEmpty ? name : "\(name): \(eintrag.detail)"
            }
        // Die Sitzung schreibt den Stand nach jedem Schritt in Patient.standJSON (vor phase = .bereit).
        checkliste = ChecklistenZeile.aus(
            standJSON: patient.standJSON,
            regelwerk: regelwerk,
            naechsterPunkt: kategorie == nil ? b?.naechsterPunkt : nil
        )
        verlauf = sitzung.verlauf.map { VerlaufEintrag($0, regelwerk: regelwerk) }
        pegel = sitzung.pegel
        letzteAntwortzeit = sitzung.letzteAntwortzeit
        vorlesen = sitzung.vorlesen
    }
}

// MARK: - SwiftData-Helfer

extension Patient {
    /// Sichere (oder von Hand gesetzte) Kategorie.
    var sichereKategorie: Kategorie? { Kategorie(code: kategorie) }
    /// Vorsichtige Annahme, solange Angaben fehlen.
    var vorlaeufigeKategorie: Kategorie? { Kategorie(code: vorlaeufig) }
    /// Noch keine sichere Kategorie.
    var istOffen: Bool { sichereKategorie == nil }
    /// Es wurde schon etwas gesagt.
    var hatVerlauf: Bool { verlaufJSON.count > 2 }

    var flaeche: KategorieFlaeche.Zustand {
        if let k = sichereKategorie { return .sicher(k, fall: nil, manuell: manuellGesetzt) }
        if hatVerlauf, let v = vorlaeufigeKategorie { return .vorlaeufig(v) }
        return .leer
    }

    /// Kategorie von Hand festlegen (bewusste Übersteuerung) oder mit `nil` wieder der App überlassen.
    /// Für Stellen ohne laufende Sitzung (PatientDetailView); gleiche Wirkung wie
    /// `TriageSitzung.kategorieSetzen`. Beim Freigeben wird die Kategorie aus dem gespeicherten Stand
    /// neu berechnet (reine Regel-Auswertung, kein Modell).
    func setzeVonHand(_ k: Kategorie?, regelwerk: Regelwerk?) {
        if let k {
            kategorie = k.rawValue
            manuellGesetzt = true
        } else {
            manuellGesetzt = false
            if hatVerlauf, let regelwerk, let stand = try? JSONDecoder().decode(Stand.self, from: standJSON) {
                let b = KernAblauf.bewertung(stand: stand, regelwerk: regelwerk, sprache: sprache,
                                             parameter: KernParameter.fuer(regelwerk: regelwerk))
                kategorie = b.kategorie?.rawValue
                vorlaeufig = b.vorlaeufig.rawValue
            } else {
                kategorie = nil
            }
        }
        geaendert = Date()
        try? modelContext?.save()
    }
}

extension Einsatz {
    /// Überschrift: erste Zeile der Lage oder Datum.
    var titel: String {
        let ersteZeile = lage
            .split(whereSeparator: \.isNewline).first
            .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        return ersteZeile.isEmpty ? String(localized: "Einsatz ohne Lagebeschreibung") : ersteZeile
    }

    var naechsteNummer: Int { (patienten.map(\.nummer).max() ?? 0) + 1 }

    /// Legt den nächsten Patienten an (fortlaufende Nummer).
    @discardableResult
    func neuerPatient(gruppe: Gruppe? = nil, in kontext: ModelContext) -> Patient {
        let p = Patient(nummer: naechsteNummer)
        kontext.insert(p)
        p.gruppe = gruppe
        patienten.append(p)
        return p
    }

    func loesche(_ patient: Patient, in kontext: ModelContext) {
        patienten.removeAll { $0.persistentModelID == patient.persistentModelID }
        kontext.delete(patient)
    }

    @discardableResult
    func neueGruppe(name: String, in kontext: ModelContext) -> Gruppe {
        let g = Gruppe(name: name)
        kontext.insert(g)
        gruppen.append(g)
        return g
    }

    /// Löscht die Gruppe; ihre Patienten bleiben erhalten (dann „Ohne Gruppe“).
    func loesche(_ gruppe: Gruppe, in kontext: ModelContext) {
        for p in patienten where p.gruppe?.persistentModelID == gruppe.persistentModelID {
            p.gruppe = nil
        }
        gruppen.removeAll { $0.persistentModelID == gruppe.persistentModelID }
        kontext.delete(gruppe)
    }

    var gruppenSortiert: [Gruppe] { gruppen.sorted { $0.erstellt < $1.erstellt } }

    func anzahl(_ k: Kategorie) -> Int { patienten.filter { $0.sichereKategorie == k }.count }
    var anzahlOffen: Int { patienten.filter(\.istOffen).count }
}

extension AppZustand {
    /// Regelwerk des Einsatzes (`Regelwerk.id` = `Einsatz.regelwerkID`). Bewusst KEIN Rückfall auf ein
    /// anderes Regelwerk: lieber eine klare Fehlermeldung als nach falschen Regeln sichten.
    func regelwerk(fuer einsatz: Einsatz) -> Regelwerk? {
        regelwerke.first { $0.id == einsatz.regelwerkID }
    }
}

// MARK: - Navigation

/// Ziele im NavigationStack der App.
enum Ziel: Hashable {
    case einsatz(Einsatz)
    case sichtung(Einsatz, Patient)
    case detail(Einsatz, Patient)
}

/// Pfad des NavigationStack – per `.environment(navigator)` an alle Bildschirme gereicht.
@Observable
final class Navigator {
    var pfad: [Ziel] = []

    func oeffne(_ ziel: Ziel) { pfad.append(ziel) }

    /// Ersetzt den obersten Bildschirm (z. B. „Nächster Patient“: Sichtung → Sichtung).
    func ersetzeOben(_ ziel: Ziel) {
        if pfad.isEmpty { pfad.append(ziel) } else { pfad[pfad.count - 1] = ziel }
    }

    /// Zurück zur Patientenliste des Einsatzes.
    func zurueckZumEinsatz() {
        while let letztes = pfad.last {
            if case .einsatz = letztes { return }
            pfad.removeLast()
        }
    }
}
