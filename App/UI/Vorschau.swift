#if DEBUG
import Foundation
import SwiftData
import SwiftUI
import TriageCore

/// Beispieldaten für SwiftUI-Previews: In-Memory-Datenbank mit einem Einsatz, zwei Gruppen, sieben Patienten.
@MainActor
enum Vorschau {
    /// App-Zustand mit festem Regelwerk und Attrappen-Modell – unabhängig von Bundle und UserDefaults.
    static let app: AppZustand = {
        let modelle = ModellVerwaltung()
        modelle.backend = .attrappe
        return AppZustand(modelle: modelle, regelwerke: [regelwerk])
    }()

    /// mSTaRT in Kurzform (wie Rules/mstart.json), direkt gebaut statt aus dem Bundle geladen.
    static let regelwerk = Regelwerk(
        id: "mstart",
        name: "mSTaRT",
        hinweis: "Flache mSTaRT-Fälle. Vor echtem Einsatz gegen die offizielle mSTaRT-Vorlage prüfen.",
        punkte: [
            "gehfaehig": Punkt(text: "kann selbst gehen", frage: "Kann die Person selbst gehen?"),
            "kritische_blutung": Punkt(text: "starke, lebensbedrohliche Blutung", frage: "Gibt es eine starke Blutung?"),
            "atmet": Punkt(text: "atmet", frage: "Atmet die Person?"),
            "atemfrequenz": Punkt(typ: "int", text: "Atemfrequenz pro Minute", frage: "Wie schnell atmet sie pro Minute?", min: 0, max: 80),
            "radialispuls": Punkt(text: "Radialispuls tastbar", frage: "Ist der Puls am Handgelenk tastbar?"),
            "befolgt": Punkt(text: "befolgt Aufforderungen", frage: "Befolgt die Person Aufforderungen?"),
        ],
        reihenfolge: ["gehfaehig", "kritische_blutung", "atmet", "atemfrequenz", "radialispuls", "befolgt"],
        faelle: [
            Fall(id: "G1", kategorie: .gruen, wenn: ["gehfaehig": .bool(true)]),
            Fall(id: "R1", kategorie: .rot, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(true)],
                 massnahme: "Blutung sofort stillen (Druckverband/Tourniquet)."),
            Fall(id: "S1", kategorie: .schwarz, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(false)]),
            Fall(id: "R2", kategorie: .rot, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true), "atemfrequenz": .vergleich(">30")]),
            Fall(id: "R3", kategorie: .rot, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true), "atemfrequenz": .vergleich("<=30"), "radialispuls": .bool(false)]),
            Fall(id: "R4", kategorie: .rot, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true), "atemfrequenz": .vergleich("<=30"), "radialispuls": .bool(true), "befolgt": .bool(false)]),
            Fall(id: "Y1", kategorie: .gelb, wenn: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true), "atemfrequenz": .vergleich("<=30"), "radialispuls": .bool(true), "befolgt": .bool(true)]),
        ]
    )

    static var container: ModelContainer { daten.container }
    static var einsatz: Einsatz { daten.einsatz }

    private static let daten: (container: ModelContainer, einsatz: Einsatz) = {
        let konfiguration = ModelConfiguration(isStoredInMemoryOnly: true)
        // In Previews darf ein Fehler hier laut scheitern.
        let container = try! ModelContainer(for: Einsatz.self, Gruppe.self, Patient.self, configurations: konfiguration)
        let kontext = container.mainContext

        let einsatz = Einsatz(
            regelwerkID: "mstart",
            lage: "Busunfall A9 bei Garching, ca. 30 Verletzte\nReisebus gegen Lkw, Bus liegt auf der Seite. Viele Reisende sprechen nur Englisch."
        )
        kontext.insert(einsatz)
        let nord = einsatz.neueGruppe(name: "Ablage Nord", in: kontext)
        let rtw = einsatz.neueGruppe(name: "RTW 3", in: kontext)

        func patient(_ kategorie: String?, vorlaeufig: String = "rot", gruppe: Gruppe?, notiz: String = "", stand: Data = Data("{}".utf8), verlauf: Data = Data("[]".utf8), manuell: Bool = false) {
            let p = einsatz.neuerPatient(gruppe: gruppe, in: kontext)
            p.kategorie = kategorie
            p.vorlaeufig = vorlaeufig
            p.notiz = notiz
            p.manuellGesetzt = manuell
            p.standJSON = stand
            p.verlaufJSON = verlauf
        }

        patient("rot", gruppe: nord, notiz: "Mann, ca. 40, blaue Jacke", stand: standRot, verlauf: verlaufRot)
        patient("gelb", vorlaeufig: "gelb", gruppe: nord, notiz: "Frau mit Unterschenkelfraktur rechts", verlauf: verlaufKurz)
        patient("gruen", vorlaeufig: "gruen", gruppe: nord, verlauf: verlaufKurz)
        patient(nil, vorlaeufig: "rot", gruppe: nord, notiz: "unter Sitzbank eingeklemmt", stand: standOffen, verlauf: verlaufOffen)
        patient("schwarz", vorlaeufig: "schwarz", gruppe: nil, verlauf: verlaufKurz)
        patient("rot", gruppe: rtw, notiz: "Kind, ca. 8 Jahre", verlauf: verlaufKurz, manuell: true)
        patient(nil, gruppe: nil)
        return (container, einsatz)
    }()

    // MARK: Daten wie in Patient.standJSON / verlaufJSON (mit den echten TriageCore-Typen kodiert)

    private static func json<T: Encodable>(_ wert: T) -> Data { (try? JSONEncoder().encode(wert)) ?? Data() }
    private static let beginn = Date(timeIntervalSinceNow: -900)

    static let standRot = json(Stand(
        werte: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true), "atemfrequenz": .zahl(34)],
        zitate: ["gehfaehig": "liegt, kann nicht aufstehen", "kritische_blutung": "nein, blutet nicht stark",
                 "atmet": "atmet schnell", "atemfrequenz": "so vierunddreißig"]
    ))

    static let standOffen = json(Stand(
        werte: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false)],
        zitate: ["gehfaehig": "lying on the floor", "kritische_blutung": "no heavy bleeding"],
        zuletztGefragt: "atmet"
    ))

    static let schritteRot: [Gespraechsschritt] = [
        Gespraechsschritt(zeit: beginn, wortlaut: "Mann, etwa 40, liegt, kann nicht aufstehen, atmet schnell",
                          sprache: "de", appFrage: "Gibt es eine starke Blutung?", vorlaeufig: .rot),
        Gespraechsschritt(zeit: beginn.addingTimeInterval(14), wortlaut: "nein, blutet nicht stark",
                          sprache: "de", appFrage: "Wie schnell atmet sie pro Minute?", vorlaeufig: .rot),
        Gespraechsschritt(zeit: beginn.addingTimeInterval(35), wortlaut: "so vierunddreißig",
                          sprache: "de", kategorie: .rot, vorlaeufig: .rot),
    ]

    static let schritteOffen: [Gespraechsschritt] = [
        Gespraechsschritt(zeit: beginn.addingTimeInterval(240), wortlaut: "she is lying on the floor, no heavy bleeding",
                          sprache: "en", appFrage: "Is the person breathing?", vorlaeufig: .rot),
        Gespraechsschritt(zeit: beginn.addingTimeInterval(258), wortlaut: "uhm, wait",
                          sprache: "en", appFrage: "Tilt the head back, look, listen, feel – is there breathing?",
                          vorlaeufig: .rot, verworfen: ["atmet"]),
    ]

    static let schritteKurz: [Gespraechsschritt] = [
        Gespraechsschritt(zeit: beginn.addingTimeInterval(500), wortlaut: "Beispielangabe", sprache: "de", vorlaeufig: .gelb),
    ]

    static let verlaufRot = json(schritteRot)
    static let verlaufOffen = json(schritteOffen)
    static let verlaufKurz = json(schritteKurz)

    // MARK: Fertige Anzeige-Werte

    static let verlauf = (schritteRot + schritteOffen).map { VerlaufEintrag($0, regelwerk: regelwerk) }

    static let checkliste: [ChecklistenZeile] = [
        ChecklistenZeile(id: "gehfaehig", text: "kann selbst gehen", wert: "nein", zitat: "liegt, kann nicht aufstehen"),
        ChecklistenZeile(id: "kritische_blutung", text: "starke, lebensbedrohliche Blutung", wert: "nein", zitat: "blutet nicht stark"),
        ChecklistenZeile(id: "atmet", text: "atmet", wert: "ja", zitat: "atmet schnell"),
        ChecklistenZeile(id: "atemfrequenz", text: "Atemfrequenz pro Minute", dran: true),
        ChecklistenZeile(id: "radialispuls", text: "Radialispuls tastbar"),
        ChecklistenZeile(id: "befolgt", text: "befolgt Aufforderungen"),
    ]

    static let zustandVorlaeufig: SichtungZustand = {
        var z = SichtungZustand(patientNummer: 7)
        z.vorlaeufig = .rot
        z.frage = "Wie schnell atmet er pro Minute?"
        z.checkliste = checkliste
        z.verlauf = schritteRot.prefix(2).map { VerlaufEintrag($0) }
        z.letzteAntwortzeit = 2.4
        z.vorlesen = true
        return z
    }()

    static let zustandRot: SichtungZustand = {
        var z = SichtungZustand(patientNummer: 7)
        z.kategorie = .rot
        z.vorlaeufig = .rot
        z.fall = "R1"
        z.massnahmen = ["Blutung sofort stillen (Druckverband/Tourniquet)."]
        z.checkliste = [
            ChecklistenZeile(id: "gehfaehig", text: "kann selbst gehen", wert: "nein", zitat: "liegt, kann nicht aufstehen"),
            ChecklistenZeile(id: "kritische_blutung", text: "starke, lebensbedrohliche Blutung", wert: "ja", zitat: "es spritzt aus dem Oberschenkel"),
        ] + checkliste.dropFirst(2).map { ChecklistenZeile(id: $0.id, text: $0.text) }
        z.verlauf = schritteRot.map { VerlaufEintrag($0) }
        z.letzteAntwortzeit = 1.9
        return z
    }()

    static let zustandAufnahme: SichtungZustand = {
        var z = SichtungZustand(patientNummer: 8)
        z.phase = .nimmtAuf
        z.vorlaeufig = .rot
        z.nachhaken = true
        z.frage = "Zwei Finger innen ans Handgelenk, daumenseitig – spürst du einen Puls?"
        z.frageOriginal = "Two fingers on the inside of the wrist, thumb side – can you feel a pulse?"
        z.checkliste = checkliste
        z.verlauf = schritteOffen.map { VerlaufEintrag($0, regelwerk: regelwerk) }
        z.hinweise = ["atmet: Zitat nicht im Gesagten gefunden"]
        z.pegel = 0.7
        return z
    }()
}

extension View {
    /// Datenbank, App-Zustand und Navigator für Previews.
    @MainActor
    func vorschauUmgebung() -> some View {
        self
            .modelContainer(Vorschau.container)
            .environment(Vorschau.app)
            .environment(Navigator())
    }
}
#endif
