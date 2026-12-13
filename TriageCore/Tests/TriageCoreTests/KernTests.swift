import Foundation
import XCTest
@testable import TriageCore

/// Prüft den Swift-Port der Methode „kern“ gegen aufgezeichnete Läufe des Python-Originals
/// (triage-app/core/triage_core/kern.py, Fixtures/kern_python.json): gleiche Prompts, gleiche Nutzer-Nachrichten,
/// gleiche Schemas, gleiche Ergebnisse (Kategorie, Rückfrage, Felder, Zustand) in jedem Schritt.
final class KernTests: XCTestCase {

    // MARK: Protokoll

    func testProtokollGrenzwerte() {
        let basis: KernFelder = ["gehfaehig": .bool(false), "kritische_blutung": .bool(false), "atmet": .bool(true),
                                 "atemfrequenz": .zahl(20), "radialispuls": .bool(true), "befolgt": .bool(true), "stridor": .bool(false)]
        let faelle: [(KernFelder, KernVariante, Kategorie)] = [
            ([:], .mstart2025, .gelb), (["atemfrequenz": .zahl(9)], .mstart2025, .rot), (["atemfrequenz": .zahl(10)], .mstart2025, .gelb),
            (["atemfrequenz": .zahl(30)], .mstart2025, .gelb), (["atemfrequenz": .zahl(31)], .mstart2025, .rot),
            (["atemfrequenz": .zahl(9)], .start, .gelb), (["atmet": .bool(false)], .mstart2025, .schwarz),
            (["atmet": .bool(false)], .feldkh, .rot), (["kritische_blutung": .bool(true)], .mstart2025, .rot),
            (["gehfaehig": .bool(true), "kritische_blutung": .bool(true)], .mstart2025, .gruen),
            (["radialispuls": .bool(false)], .mstart2025, .rot), (["stridor": .bool(true)], .feldkh, .rot),
            (["stridor": .bool(true)], .mstart2025, .gelb),
        ]
        for (d, v, soll) in faelle {
            XCTAssertEqual(KernProtokoll.label(basis.merging(d) { $1 }, v), soll, "\(d) \(v)")
        }
        XCTAssertNil(KernProtokoll.label(["gehfaehig": .bool(false)]))
        XCTAssertEqual(KernProtokoll.offen(["gehfaehig": .bool(false), "atemfrequenz": .zahl(40)]), [.rot])
        XCTAssertEqual(KernProtokoll.offen(["gehfaehig": .bool(false)]), [.rot, .gelb, .schwarz])
    }

    // MARK: Gleichheit mit Python

    struct Aufruf: Decodable { let system: String?; let user: String; let schema: String; let antwort: String }
    struct Erwartet: Decodable {
        let kategorie: String?; let vorlaeufig: String; let frage: String?; let gefragte_felder: [String]
        let felder: [String: Wert]; let state: Zustand
    }
    struct Zustand: Decodable { let gefragt: [String]; let frage_text: String?; let uebersprungen: [String]; let nachgehakt: [String] }
    struct Schritt: Decodable { let text: String; let aufrufe: [Aufruf]; let erwartet: Erwartet }
    struct Params: Decodable {
        let variante: String; let verifiziere: Bool; let verify_alarm: Bool; let verify_sammel: Bool; let fragekontext: Bool
        let politik: String; let sammel_k: Int; let zahl_fix: Bool; let geh_konsistenz: Bool; let puls_streng: Bool
        let rot_kurz: Bool; let polaritaet: Bool
    }
    struct Dialog: Decodable { let id: String; let params: Params; let schritte: [Schritt] }

    final class Abspieler: @unchecked Sendable {
        var aufrufe: [Aufruf]; var i = 0; var fehler: [String] = []
        init(_ a: [Aufruf]) { aufrufe = a }
        func antworte(_ system: String, _ user: String, _ schema: String) -> String {
            guard i < aufrufe.count else { fehler.append("zu viele Modellaufrufe"); return "{}" }
            let a = aufrufe[i]; i += 1
            if let s = a.system, s != system { fehler.append("System-Prompt weicht ab (Aufruf \(i))") }
            if a.user != user { fehler.append("Nutzer-Nachricht weicht ab (Aufruf \(i)):\n  py: \(a.user)\n  sw: \(user)") }
            if a.schema != schema { fehler.append("Schema weicht ab (Aufruf \(i)):\n  py: \(a.schema)\n  sw: \(schema)") }
            return a.antwort
        }
    }

    func testGleichMitPython() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "kern_python", withExtension: "json", subdirectory: "Fixtures"))
        let dialoge = try JSONDecoder().decode([Dialog].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(dialoge.count, 200)
        var schritte = 0
        for d in dialoge {
            var p = KernParameter()
            p.variante = KernVariante(rawValue: d.params.variante)!
            p.verifiziere = d.params.verifiziere; p.verifyAlarm = d.params.verify_alarm; p.verifySammel = d.params.verify_sammel
            p.fragekontext = d.params.fragekontext; p.politik = d.params.politik; p.sammelK = d.params.sammel_k
            p.zahlFix = d.params.zahl_fix; p.gehKonsistenz = d.params.geh_konsistenz; p.pulsStreng = d.params.puls_streng
            p.rotKurz = d.params.rot_kurz; p.polaritaet = d.params.polaritaet
            var felder: KernFelder = [:], zitate: [String: String] = [:], zustand = KernZustand()
            for (n, s) in d.schritte.enumerated() {
                let ab = Abspieler(s.aufrufe)
                let e = try await KernAblauf.schritt(text: s.text, felder: felder, zitate: zitate, zustand: zustand, parameter: p) { sys, u, sch in
                    ab.antworte(sys, u, sch)
                }
                let wo = "\(d.id) \(d.params.variante) Schritt \(n + 1)"
                XCTAssertEqual(ab.fehler, [], wo)
                XCTAssertEqual(ab.i, s.aufrufe.count, "\(wo): Zahl der Modellaufrufe")
                XCTAssertEqual(e.kategorie?.rawValue, s.erwartet.kategorie, wo)
                XCTAssertEqual(e.vorlaeufig.rawValue, s.erwartet.vorlaeufig, wo)
                XCTAssertEqual(e.frageDeutsch, s.erwartet.frage, wo)
                XCTAssertEqual(e.gefragteFelder, s.erwartet.gefragte_felder, wo)
                XCTAssertEqual(e.felder, s.erwartet.felder, wo)
                XCTAssertEqual(e.zustand.gefragt, s.erwartet.state.gefragt, wo)
                XCTAssertEqual(e.zustand.frageText, s.erwartet.state.frage_text, wo)
                XCTAssertEqual(e.zustand.uebersprungen, s.erwartet.state.uebersprungen, wo)
                XCTAssertEqual(e.zustand.nachgehakt, s.erwartet.state.nachgehakt, wo)
                felder = e.felder; zitate = e.zitate; zustand = e.zustand
                schritte += 1
            }
        }
        print("kern: \(dialoge.count) Dialoge, \(schritte) Schritte identisch mit Python")
    }

    /// Das Beispiel aus der Erklärung: AF > 30 bei nicht gehfähigem, atmendem Patienten → rot ohne Rückfrage,
    /// auch wenn die Blutung noch offen ist (fehlende Felder ändern nichts mehr).
    func testBeispielRotOhneRueckfrage() async throws {
        let antwort = #"{"gehfaehig": {"zitat": "kann nicht aufstehen", "wert": "nein"}, "kritische_blutung": {"zitat": "", "wert": "nicht_gesagt"}, "atmet": {"zitat": "atmet schnell", "wert": "ja"}, "atemfrequenz": {"zitat": "9 in 15 Sekunden", "zahl": 36}, "radialispuls": {"zitat": "", "wert": "nicht_gesagt"}, "befolgt": {"zitat": "", "wert": "nicht_gesagt"}}"#
        let e = try await KernAblauf.schritt(text: "Mann, Mitte 50, liegt, kann nicht aufstehen, atmet schnell, ich zähle 9 in 15 Sekunden.",
                                             felder: [:], zitate: [:], zustand: KernZustand()) { _, _, schema in
            schema.contains("antwort") ? #"{"antwort": "ja"}"# : antwort
        }
        XCTAssertEqual(e.kategorie, .rot)
        XCTAssertTrue(e.gefragteFelder.isEmpty)
        XCTAssertEqual(e.felder["atemfrequenz"], .zahl(36))
    }

    /// Falsch umgerechnete AF (Modell: 18 statt 36) wird verworfen → Rückfrage statt falscher Kategorie.
    func testFalscheUmrechnungWirdVerworfen() async throws {
        let antwort = #"{"gehfaehig": {"zitat": "kann nicht aufstehen", "wert": "nein"}, "kritische_blutung": {"zitat": "", "wert": "nicht_gesagt"}, "atmet": {"zitat": "atmet", "wert": "ja"}, "atemfrequenz": {"zitat": "9 in 15 Sekunden", "zahl": 18}, "radialispuls": {"zitat": "", "wert": "nicht_gesagt"}, "befolgt": {"zitat": "", "wert": "nicht_gesagt"}}"#
        let e = try await KernAblauf.schritt(text: "Mann, Mitte 50, liegt, kann nicht aufstehen, atmet schnell, ich zähle 9 in 15 Sekunden.",
                                             felder: [:], zitate: [:], zustand: KernZustand()) { _, _, schema in
            schema.contains("antwort") ? #"{"antwort": "ja"}"# : antwort
        }
        XCTAssertNil(e.kategorie)
        XCTAssertNil(e.felder["atemfrequenz"])
        XCTAssertTrue(e.gefragteFelder.contains("atemfrequenz"))
        XCTAssertTrue(e.spur.pruefungen.contains { $0.feld == "atemfrequenz" && !$0.ok })
    }
}
