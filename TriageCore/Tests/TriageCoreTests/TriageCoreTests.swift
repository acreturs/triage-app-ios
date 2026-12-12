import Foundation
import XCTest
@testable import TriageCore

final class TriageCoreTests: XCTestCase {

    func mstart() throws -> Regelwerk {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "mstart", withExtension: "json", subdirectory: "Fixtures"))
        return try Regelwerk.laden(url: url)
    }

    // MARK: Regelwerk

    func testRegelwerkLaden() throws {
        let rw = try mstart()
        XCTAssertEqual(rw.id, "mstart")
        XCTAssertEqual(rw.name, "mSTaRT")
        XCTAssertEqual(rw.reihenfolge.first, "gehfaehig")
        XCTAssertEqual(rw.faelle.count, 7)
        XCTAssertEqual(rw.punkte["atemfrequenz"]?.max, 80)
        XCTAssertEqual(rw.punkte["gehfaehig"]?.frage.text("en"), "Can the person walk on their own?")
        XCTAssertEqual(rw.punkte["gehfaehig"]?.frage.text(nil), "Kann die Person selbst gehen?")
        XCTAssertNil(rw.punkte["gehfaehig"]?.frage.text("fr"))
        // Roundtrip über Codable
        let wieder = try JSONDecoder().decode(Regelwerk.self, from: JSONEncoder().encode(rw))
        XCTAssertEqual(wieder.name, "mSTaRT")
        XCTAssertEqual(wieder.reihenfolge, rw.reihenfolge)
    }

    func testRegelwerkFehler() {
        let unbekannt = #"{"punkte": {"a": {"typ": "bool", "text": "a"}}, "faelle": [{"id": "X", "kategorie": "rot", "wenn": {"b": true}}]}"#
        XCTAssertThrowsError(try Regelwerk.laden(json: Data(unbekannt.utf8), id: "t")) { e in
            XCTAssertTrue("\(e)".contains("unbekannten Punkt"))
        }
        XCTAssertThrowsError(try Regelwerk.laden(json: Data("{kaputt".utf8), id: "t"))
        let vergleich = #"{"punkte": {"f": {"typ": "int", "text": "f"}}, "faelle": [{"id": "X", "kategorie": "rot", "wenn": {"f": "ca. 30"}}]}"#
        XCTAssertThrowsError(try Regelwerk.laden(json: Data(vergleich.utf8), id: "t"))
    }

    func testLokalisiert() throws {
        let a = try JSONDecoder().decode(Lokalisiert.self, from: Data(#""Hallo""#.utf8))
        XCTAssertEqual(a.text(nil), "Hallo")
        XCTAssertEqual(a.text("de-DE"), "Hallo")
        XCTAssertNil(a.text("en"))
        let b = try JSONDecoder().decode(Lokalisiert.self, from: Data(#"{"en": "Hi", "fr": "Salut"}"#.utf8))
        XCTAssertEqual(b.text(nil), "Hi")
        XCTAssertEqual(b.text("FR"), "Salut")
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(a), as: UTF8.self), #""Hallo""#)
    }

    func testStandCodable() throws {
        let leer = try JSONDecoder().decode(Stand.self, from: Data("{}".utf8))
        XCTAssertTrue(leer.werte.isEmpty)
        var s = Stand()
        s.werte = ["atemfrequenz": .zahl(34), "atmet": .bool(true)]
        s.zitate = ["atmet": "atmet"]
        s.zuletztGefragt = "radialispuls"
        let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        XCTAssertTrue(json.contains("34") && !json.contains("34.0"))
        XCTAssertEqual(try JSONDecoder().decode(Stand.self, from: Data(json.utf8)), s)
    }

    // MARK: Zahlwörter

    func testZahlwoerter() {
        XCTAssertEqual(Zahlwoerter.wortZuZahl("fünfunddreißig"), 35)
        XCTAssertEqual(Zahlwoerter.wortZuZahl("zweiunddreissig"), 32)
        XCTAssertEqual(Zahlwoerter.wortZuZahl("zwölf"), 12)
        XCTAssertEqual(Zahlwoerter.wortZuZahl("hundertzwanzig"), 120)
        XCTAssertEqual(Zahlwoerter.wortZuZahl("einhundertvierundvierzig"), 144)
        XCTAssertEqual(Zahlwoerter.wortZuZahl("Vierundzwanzig"), 24)
        XCTAssertNil(Zahlwoerter.wortZuZahl("patient"))
        XCTAssertEqual(Zahlwoerter.wortZuZahl("seventeen"), 17)
        XCTAssertEqual(Zahlwoerter.normalisiere("ein Patient, atmet so vierunddreißig"), "ein Patient, atmet so 34")
        XCTAssertEqual(Zahlwoerter.normalisiere("one patient, breathing about thirty-four"), "one patient, breathing about 34")
        XCTAssertEqual(Zahlwoerter.normalisiere("eight in fifteen seconds, ninety nine"), "8 in 15 seconds, 99")
        XCTAssertEqual(Zahlwoerter.normalisiere("Frequenz 007"), "Frequenz 7")
    }

    // MARK: Belege

    func testEvidence() {
        let t = "Äh, die Frau atmet so schnell, so fünfunddreißig."
        XCTAssertTrue(Belegpruefung.evidenceOK("so fünfunddreißig", text: t))
        XCTAssertTrue(Belegpruefung.evidenceOK("atmet so schnell", text: t))
        XCTAssertFalse(Belegpruefung.evidenceOK("Radialispuls tastbar", text: t))
        XCTAssertTrue(Belegpruefung.evidenceOK("so 35", text: t))
        XCTAssertTrue(Belegpruefung.evidenceOK("kann nicht aufstehn", text: "Liegt, kann nicht aufstehen."))  // Tippfehler toleriert
        XCTAssertFalse(Belegpruefung.evidenceOK("", text: t))
        XCTAssertFalse(Belegpruefung.evidenceOK(nil, text: t))
        XCTAssertTrue(Belegpruefung.evidenceOK("thirty four", text: "breathing about thirty-four"))
    }

    func testSequenceMatcherWiePython() {
        // Referenzwerte aus difflib.SequenceMatcher(None, a, b).ratio()
        XCTAssertEqual(Belegpruefung.aehnlichkeit("abxcd", "abcd"), 0.8888888888888888, accuracy: 1e-12)
        XCTAssertEqual(Belegpruefung.aehnlichkeit("puls gut", "puls ist"), 0.75, accuracy: 1e-12)
        XCTAssertEqual(Belegpruefung.aehnlichkeit("kann nicht aufstehn", "kann nicht aufstehen"), 0.9743589743589743, accuracy: 1e-12)
        XCTAssertEqual(Belegpruefung.aehnlichkeit("radialispuls tastbar", "liegt kann nicht au"), 0.15384615384615385, accuracy: 1e-12)
        // autojunk (ab 200 Zeichen)
        XCTAssertEqual(Belegpruefung.aehnlichkeit(String(repeating: "ab ", count: 100),
                                                  String(repeating: "ab ", count: 90) + String(repeating: "xyz", count: 10)), 0.9, accuracy: 1e-12)
        XCTAssertEqual(Belegpruefung.aehnlichkeit(String(repeating: "der patient ", count: 20),
                                                  String(repeating: "die patientin ", count: 18)), 0.0040650406504065045, accuracy: 1e-12)
        XCTAssertEqual(Belegpruefung.aehnlichkeit("", ""), 1.0)
    }

    func testBelegZahl() {
        XCTAssertFalse(Belegpruefung.belegZahlOK(24, beleg: "so zweiundzwanzig"))
        XCTAssertTrue(Belegpruefung.belegZahlOK(32, beleg: "acht in fünfzehn Sekunden"))
        XCTAssertTrue(Belegpruefung.belegZahlOK(24, beleg: "6 in 15 Sekunden"))
        XCTAssertTrue(Belegpruefung.belegZahlOK(34, beleg: "so vierunddreißig"))
        XCTAssertTrue(Belegpruefung.belegZahlOK(36, beleg: "nine in fifteen seconds"))
        XCTAssertTrue(Belegpruefung.belegZahlOK(12, beleg: "atmet ruhig"))  // keine Zahl im Beleg
        XCTAssertTrue(Belegpruefung.belegZahlOK(12.5, beleg: "12,5"))
    }

    // MARK: Fallwahl

    func belegJSON(wortlaut: String, fall: String, sprache: String = "de", _ belege: [(String, String, String)]) -> String {
        let b = belege.map { "\"\($0.0)\": {\"wert\": \($0.1), \"zitat\": \"\($0.2)\"}" }.joined(separator: ", ")
        return "{\"wortlaut\": \"\(wortlaut)\", \"sprache\": \"\(sprache)\", \"fall\": \"\(fall)\", \"belege\": {\(b)}}"
    }

    func testHalluzinationVerworfenUndRueckfrage() throws {
        let rw = try mstart()
        let antwort = belegJSON(wortlaut: "x", fall: "Y1", [
            ("gehfaehig", "false", "kann nicht aufstehen"),
            ("atmet", "true", "atmet ruhig"),
            ("radialispuls", "true", "Puls gut"),
        ])
        let r = TriageAblauf.verarbeite(antwort: antwort, gesagt: "Liegt, kann nicht aufstehen, atmet ruhig.",
                                        unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertNil(r.stand.werte["radialispuls"])  // erfundenes Zitat verworfen
        XCTAssertEqual(r.schritt.verworfen, ["radialispuls"])
        XCTAssertTrue(r.pruefung.contains { $0.punkt == "radialispuls" && $0.ergebnis == "verworfen" })
        XCTAssertNil(r.bewertung.kategorie)
        XCTAssertEqual(r.bewertung.vorlaeufig, .rot)
        XCTAssertEqual(r.bewertung.naechsterPunkt, "kritische_blutung")
        XCTAssertEqual(r.bewertung.frage, "Gibt es eine starke Blutung?")
        XCTAssertFalse(r.bewertung.nachhaken)
        XCTAssertEqual(r.stand.zuletztGefragt, "kritische_blutung")
        XCTAssertEqual(r.stand.zitate["gehfaehig"], "kann nicht aufstehen")

        // gleiche Frage nochmal -> nachhaken
        let r2 = TriageAblauf.verarbeite(antwort: #"{"wortlaut":"nein","sprache":"de","fall":"Y1","belege":{}}"#, gesagt: "nein",
                                         unabhaengigesTranskript: nil, stand: r.stand, regelwerk: rw)
        XCTAssertTrue(r2.bewertung.nachhaken)
        XCTAssertTrue(r2.bewertung.frage?.hasPrefix("Spritzt") ?? false)
        XCTAssertEqual(r2.schritt.appFrage, r2.bewertung.frage)
    }

    func testVollstaendigRot() throws {
        let rw = try mstart()
        let t = "Liegt, kann nicht aufstehen, blutet nicht stark, atmet, so vierunddreißig."
        let antwort = belegJSON(wortlaut: t, fall: "R2", [
            ("gehfaehig", "false", "kann nicht aufstehen"),
            ("kritische_blutung", "false", "blutet nicht stark"),
            ("atmet", "true", "atmet"),
            ("atemfrequenz", "34", "so vierunddreißig"),
        ])
        let r = TriageAblauf.verarbeite(antwort: antwort, gesagt: t, unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertEqual(r.bewertung.kategorie, .rot)
        XCTAssertEqual(r.bewertung.fall, "R2")
        XCTAssertNil(r.bewertung.frage)
        XCTAssertNil(r.bewertung.naechsterPunkt)
        XCTAssertEqual(r.stand.werte["atemfrequenz"], .zahl(34))
        XCTAssertEqual(r.schritt.kategorie, .rot)
        XCTAssertTrue(r.pruefung.allSatisfy { $0.ergebnis == "ok" })
    }

    func testZahlPasstNichtUndBereich() throws {
        let rw = try mstart()
        let t = "liegt, kann nicht aufstehen, atmet, so zweiundzwanzig"
        let r = TriageAblauf.verarbeite(antwort: belegJSON(wortlaut: t, fall: "Y1", [("atemfrequenz", "24", "so zweiundzwanzig")]),
                                        gesagt: t, unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertNil(r.stand.werte["atemfrequenz"])
        XCTAssertTrue(r.pruefung.contains { $0.detail.contains("Zahl im Zitat passt nicht") })
        let t2 = "Frequenz 120"
        let r2 = TriageAblauf.verarbeite(antwort: belegJSON(wortlaut: t2, fall: "R2", [("atemfrequenz", "120", "Frequenz 120")]),
                                         gesagt: t2, unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertTrue(r2.pruefung.contains { $0.detail.contains("außerhalb") })
        let r3 = TriageAblauf.verarbeite(antwort: belegJSON(wortlaut: t, fall: "Y1", [("atmet", "\"ja\"", "atmet")]),
                                         gesagt: t, unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertTrue(r3.pruefung.contains { $0.detail.contains("falscher Typ") })
    }

    func testEnglischUndUebersetzung() throws {
        let rw = try mstart()
        let t = "He is lying down, cannot get up, breathing about thirty-four."
        let antwort = belegJSON(wortlaut: t, fall: "R2", sprache: "en", [
            ("gehfaehig", "false", "cannot get up"),
            ("atmet", "true", "breathing"),
            ("atemfrequenz", "34", "about thirty-four"),
        ])
        let r = TriageAblauf.verarbeite(antwort: antwort, gesagt: nil, unabhaengigesTranskript: t, stand: Stand(), regelwerk: rw)
        XCTAssertEqual(r.schritt.sprache, "en")
        XCTAssertEqual(r.stand.werte["atemfrequenz"], .zahl(34))
        // R1 und R2 sind noch möglich, beide rot -> Kategorie schon sicher
        XCTAssertEqual(r.bewertung.kategorie, .rot)
        XCTAssertEqual(r.bewertung.fall, "R1/R2")
        XCTAssertFalse(r.pruefung.contains { $0.ergebnis == "hinweis" })

        let nurLiegt = Stand(werte: ["gehfaehig": .bool(false)])
        let en = TriageAblauf.bewerte(stand: nurLiegt, regelwerk: rw, gewaehlt: "R2", sprache: "en")
        XCTAssertEqual(en.naechsterPunkt, "kritische_blutung")
        XCTAssertEqual(en.frage, "Is there severe bleeding?")
        XCTAssertEqual(en.frageDeutsch, "Gibt es eine starke Blutung?")

        // Sprache ohne hinterlegte Übersetzung -> frage nil, Übersetzungsprompt
        let fr = TriageAblauf.bewerte(stand: nurLiegt, regelwerk: rw, gewaehlt: "R2", sprache: "fr")
        XCTAssertNil(fr.frage)
        XCTAssertTrue(fr.brauchtUebersetzung)
        let p = TriageAblauf.uebersetzungsPrompt(frage: fr.frageDeutsch!, zielsprache: "fr")
        XCTAssertTrue(p.system.contains("Französisch"))
        XCTAssertEqual(p.user, "Gibt es eine starke Blutung?")
    }

    func testOhneTranskriptHinweisUndKaputtesJSON() throws {
        let rw = try mstart()
        let antwort = "Hier: " + belegJSON(wortlaut: "Er läuft herum.", fall: "G1", [("gehfaehig", "true", "läuft herum")]) + " Ende"
        let r = TriageAblauf.verarbeite(antwort: antwort, gesagt: nil, unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertEqual(r.pruefung.first?.ergebnis, "hinweis")
        XCTAssertEqual(r.schritt.wortlaut, "Er läuft herum.")
        XCTAssertEqual(r.bewertung.kategorie, .gruen)

        let k = TriageAblauf.verarbeite(antwort: "Ich weiß es nicht.", gesagt: "äh", unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertEqual(k.pruefung.first?.ergebnis, "fehler")
        XCTAssertEqual(k.bewertung.vorlaeufig, .rot)
        XCTAssertEqual(k.bewertung.naechsterPunkt, "gehfaehig")
    }

    func testMassnahmeUndWiderspruch() throws {
        let rw = try mstart()
        let b = TriageAblauf.bewerte(stand: Stand(werte: ["gehfaehig": .bool(false), "kritische_blutung": .bool(true)]),
                                     regelwerk: rw, gewaehlt: nil, sprache: "en")
        XCTAssertEqual(b.kategorie, .rot)
        XCTAssertEqual(b.fall, "R1")
        XCTAssertEqual(b.massnahmen, ["Stop the bleeding immediately (pressure bandage/tourniquet)."])
        // nur noch eine Kategorie möglich, aber kein Fall erfüllt
        let nurRot = TriageAblauf.bewerte(stand: Stand(werte: ["gehfaehig": .bool(false), "kritische_blutung": .bool(false),
                                                               "atmet": .bool(true), "radialispuls": .bool(false)]),
                                          regelwerk: rw, gewaehlt: nil, sprache: nil)
        XCTAssertEqual(nurRot.moeglich, [.rot])
        // R2 (>30) und R3 (<=30, kein Puls) sind beide rot -> Kategorie sicher ohne Atemfrequenz
        XCTAssertEqual(nurRot.kategorie, .rot)
        XCTAssertEqual(nurRot.fall, "R2/R3")
        // Widerspruch: kein Fall mehr möglich
        var punkte = rw.punkte
        punkte["x"] = Punkt(text: "x")
        let eng = Regelwerk(id: "e", punkte: punkte, reihenfolge: rw.reihenfolge + ["x"],
                            faelle: [Fall(id: "A", kategorie: .gelb, wenn: ["x": .bool(true)])])
        let w = TriageAblauf.bewerte(stand: Stand(werte: ["x": .bool(false)]), regelwerk: eng, gewaehlt: nil, sprache: nil)
        XCTAssertNil(w.kategorie)
        XCTAssertEqual(w.vorlaeufig, .rot)
        XCTAssertTrue(w.frage?.hasPrefix("Die Angaben widersprechen sich") ?? false)
    }

    func testEigenerBaum() throws {
        let baum = #"{"punkte": {"bewusstlos": {"typ": "bool", "text": "bewusstlos", "frage": "Ist die Person bewusstlos?"}, "abc": {"text": "zweiter Punkt"}}, "faelle": [{"id": "A", "kategorie": "rot", "wenn": {"bewusstlos": true}}, {"id": "B", "kategorie": "gruen", "wenn": {"bewusstlos": false, "abc": true}}]}"#
        let rw = try Regelwerk.laden(json: Data(baum.utf8), id: "eigen")
        XCTAssertEqual(rw.name, "eigen")
        XCTAssertEqual(rw.reihenfolge, ["bewusstlos", "abc"])  // Reihenfolge aus dem JSON
        XCTAssertEqual(rw.punkte["abc"]?.frage.text(nil), "zweiter Punkt?")
        XCTAssertEqual(rw.punkte["bewusstlos"]?.nachhaken.text(nil), "Ist die Person bewusstlos?")
        let r = TriageAblauf.verarbeite(antwort: #"{"wortlaut": "", "fall": "A", "belege": {"bewusstlos": {"wert": true, "zitat": "ist bewusstlos"}}}"#,
                                        gesagt: "Er ist bewusstlos.", unabhaengigesTranskript: nil, stand: Stand(), regelwerk: rw)
        XCTAssertEqual(r.bewertung.kategorie, .rot)
        XCTAssertEqual(r.bewertung.fall, "A")
        let leer = TriageAblauf.bewerte(stand: Stand(), regelwerk: rw, gewaehlt: nil, sprache: nil)
        XCTAssertEqual(leer.frage, "Ist die Person bewusstlos?")
    }

    // MARK: Prompt und Schema

    func testPromptUndSchema() throws {
        let rw = try mstart()
        let sys = TriageAblauf.systemPrompt(regelwerk: rw, lage: "Busunfall, 30 Verletzte.", zusatz: "Kurz antworten.")
        XCTAssertTrue(sys.hasPrefix("Du hörst einem Sanitäter"))
        XCTAssertTrue(sys.contains("Gib in \"sprache\" die Sprache der Äußerung an"))
        XCTAssertTrue(sys.contains("Busunfall, 30 Verletzte."))
        XCTAssertTrue(sys.contains("Kurz antworten."))
        XCTAssertTrue(sys.contains("- R2: NICHT kann selbst gehen · NICHT starke, lebensbedrohliche Blutung · atmet · Atemfrequenz pro Minute >30"))
        XCTAssertTrue(sys.hasSuffix("Punkte (Namen für 'belege'): gehfaehig, kritische_blutung, atmet, atemfrequenz, radialispuls, befolgt"))
        XCTAssertFalse(TriageAblauf.systemPrompt(regelwerk: rw, lage: " ", zusatz: nil).contains("Lage"))

        let schema = TriageAblauf.jsonSchema(regelwerk: rw)
        let d = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(schema.utf8)) as? [String: Any])
        let req = try XCTUnwrap(d["required"] as? [String])
        XCTAssertEqual(req, ["wortlaut", "sprache", "fall", "belege"])
        let props = try XCTUnwrap(d["properties"] as? [String: Any])
        XCTAssertNotNil(props["sprache"])
        let fall = try XCTUnwrap(props["fall"] as? [String: Any])
        XCTAssertEqual(fall["enum"] as? [String], ["G1", "R1", "S1", "R2", "R3", "R4", "Y1"])
        XCTAssertTrue(schema.contains(#""atemfrequenz": {"anyOf": [{"type": "null"}, {"type": "object", "properties": {"wert": {"type": "integer"}"#))

        var s = Stand()
        XCTAssertEqual(TriageAblauf.userNachricht(stand: s, gesagt: nil), #"{"bisher_bestaetigt": {}, "gesagt": "(siehe Audio)"}"#)
        s.werte = ["atmet": .bool(true), "atemfrequenz": .zahl(34)]
        XCTAssertEqual(TriageAblauf.userNachricht(stand: s, gesagt: "Puls \"da\""),
                       #"{"bisher_bestaetigt": {"atemfrequenz": 34, "atmet": true}, "gesagt": "Puls \"da\""}"#)
    }

    func testJSONParser() throws {
        let w = try JSONWert.parse(#"{"a": [1, -2.5e1, true, null, "xä😀\n"], "b": {}}"#)
        XCTAssertEqual(w["a"]?.json, #"[1, -25, true, null, "xä😀\n"]"#)
        XCTAssertThrowsError(try JSONWert.parse("{\"a\": }"))
    }
}
