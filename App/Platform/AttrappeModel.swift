import Foundation

/// Attrappe für SwiftUI-Vorschau und Simulator ohne Netz.
/// Baut aus dem JSON-Schema von TriageCore eine passende Antwort und füllt sie mit einfachen
/// Schlüsselwort-Heuristiken aus dem Nutzertext (ja/nein, Zahlen). Ohne Schema (Übersetzung)
/// gibt sie den Text mit Sprach-Präfix zurück.
final class AttrappeModel: TriageModel, @unchecked Sendable {
    let name = "Attrappe (ohne Modell)"
    let hoertAudio = false
    let verzoegerung: Duration

    init(verzoegerung: Duration = .milliseconds(600)) { self.verzoegerung = verzoegerung }

    func vorbereiten() async throws {}

    func antworte(system: String, user: String, audioWAV: Data?, jsonSchema: String?) async throws -> String {
        try? await Task.sleep(for: verzoegerung)
        guard let jsonSchema,
              let daten = jsonSchema.data(using: .utf8),
              let schema = try? JSONSerialization.jsonObject(with: daten) as? [String: Any] else {
            // Übersetzungsanfrage o. Ä.: letzte nicht-leere Zeile zurückgeben
            let zeile = user.split(separator: "\n").last.map(String.init) ?? user
            return "[EN] " + zeile.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let gesagt = Self.gesagterText(aus: user)
        // Methode „kern“: Gegencheck immer bestätigen, Extraktion mit einfachen Stichworten
        if let props = schema["properties"] as? [String: Any] {
            if props["antwort"] != nil { return #"{"antwort": "ja"}"# }
            if props.keys.allSatisfy({ $0.hasPrefix("c") && Int($0.dropFirst()) != nil }) {
                let alle = Dictionary(uniqueKeysWithValues: props.keys.map { ($0, "ja") })
                let d = try JSONSerialization.data(withJSONObject: alle, options: [.sortedKeys])
                return String(data: d, encoding: .utf8) ?? "{}"
            }
            if props["gehfaehig"] != nil { return Self.kernAntwort(gesagt: gesagt, felder: Array(props.keys)) }
        }
        let wert = Fueller(text: gesagt.lowercased(), original: gesagt).wert(schema: schema, schluessel: nil)
        let ausgabe = try JSONSerialization.data(withJSONObject: wert ?? [String: Any](), options: [.sortedKeys])
        return String(data: ausgabe, encoding: .utf8) ?? "{}"
    }

    /// Extraktion für kern: {feld: {zitat, wert}} mit wörtlichem Stichwort als Zitat, AF aus der ersten Zahl.
    static func kernAntwort(gesagt: String, felder: [String]) -> String {
        let text = gesagt.lowercased()
        let stichworte: [String: [String]] = [
            "gehfaehig": ["geht", "gehen", "läuft", "laufen", "gehfähig"], "kritische_blutung": ["blutung", "blutet"],
            "atmet": ["atmet", "atmung"], "radialispuls": ["puls"], "befolgt": ["befolgt", "drückt", "hand"],
            "stridor": ["stridor", "pfeif"],
        ]
        var obj: [String: Any] = [:]
        for f in felder {
            if f == "atemfrequenz" {
                let zahl = text.split(whereSeparator: { !$0.isNumber }).first.map(String.init)
                obj[f] = ["zitat": zahl ?? "", "zahl": zahl.flatMap { Int($0) } ?? NSNull()]
                continue
            }
            guard let wort = stichworte[f]?.first(where: { text.contains($0) }), let r = text.range(of: wort) else {
                obj[f] = ["zitat": "", "wert": "nicht_gesagt"]; continue
            }
            let von = text.index(r.lowerBound, offsetBy: -min(12, text.distance(from: text.startIndex, to: r.lowerBound)))
            let bis = text.index(r.upperBound, offsetBy: min(8, text.distance(from: r.upperBound, to: text.endIndex)))
            let umfeld = String(text[von..<bis])
            let verneint = ["nicht", "kein", "nein"].contains { umfeld.contains($0) }
            // Zitat aus dem Original (Groß-/Kleinschreibung), damit die Zitatprüfung es findet
            let o = gesagt.range(of: String(text[von..<r.upperBound]), options: .caseInsensitive).map { String(gesagt[$0]) } ?? wort
            obj[f] = ["zitat": o, "wert": verneint ? "nein" : "ja"]
        }
        let d = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data()
        return String(data: d, encoding: .utf8) ?? "{}"
    }

    /// Holt "gesagt" aus der Nutzer-Nachricht von `TriageAblauf.userNachricht` ({"bisher_bestaetigt":…, "gesagt":…}),
    /// sonst die ganze Nachricht.
    static func gesagterText(aus user: String) -> String {
        if let daten = user.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: daten) as? [String: Any],
           let gesagt = obj["gesagt"] as? String {
            return gesagt == "(siehe Audio)" ? "" : gesagt
        }
        return user
    }
}

/// Erzeugt einen schema-konformen Wert (Objekt, Array, enum, Typen, Nullable über "type": [.., "null"]).
private struct Fueller {
    let text: String
    let original: String

    func wert(schema: [String: Any], schluessel: String?) -> Any? {
        if let konstante = schema["const"] { return konstante }
        if let auswahl = schema["enum"] as? [Any] { return enumWahl(auswahl, schluessel: schluessel) }
        if let varianten = (schema["anyOf"] ?? schema["oneOf"]) as? [[String: Any]] {
            let ohneNull = varianten.first(where: { ($0["type"] as? String) != "null" }) ?? varianten.first ?? [:]
            let hatNull = varianten.contains { ($0["type"] as? String) == "null" }
            // Beleg-Objekt {wert, zitat} von TriageCore: nur füllen, wenn der Text etwas dazu hergibt.
            if let props = ohneNull["properties"] as? [String: Any], props["wert"] != nil, props["zitat"] != nil {
                let wertTyp = (props["wert"] as? [String: Any])?["type"] as? String
                if let b = beleg(schluessel: schluessel, typ: wertTyp) { return b }
                return hatNull ? NSNull() : wert(schema: ohneNull, schluessel: schluessel)
            }
            return wert(schema: ohneNull, schluessel: schluessel)
        }
        var typen: [String] = []
        if let t = schema["type"] as? String { typen = [t] }
        if let t = schema["type"] as? [String] { typen = t }
        let nullErlaubt = typen.contains("null")
        let typ = typen.first(where: { $0 != "null" }) ?? (schema["properties"] != nil ? "object" : "string")

        switch typ {
        case "object":
            let props = schema["properties"] as? [String: Any] ?? [:]
            var obj: [String: Any] = [:]
            for (k, v) in props {
                guard let unter = v as? [String: Any] else { continue }
                obj[k] = wert(schema: unter, schluessel: k) ?? NSNull()
            }
            return obj
        case "array":
            if let items = schema["items"] as? [String: Any], (schema["minItems"] as? Int ?? 0) > 0 {
                return [wert(schema: items, schluessel: schluessel) ?? NSNull()]
            }
            return [Any]()
        case "boolean":
            if let b = jaNein(fuer: schluessel) { return b }
            return nullErlaubt ? NSNull() : false
        case "integer", "number":
            if let s = schluessel?.lowercased(), s.contains("frequenz") || s.contains("zahl") || s.contains("wert"),
               let z = ersteZahl() { return z }
            return nullErlaubt ? NSNull() : 0
        default:
            let s = schluessel?.lowercased() ?? ""
            if s.contains("sprache") || s == "lang" || s == "language" { return "de" }
            if s.contains("wortlaut") || s.contains("transkript") || s.contains("gesagt") { return original }
            if s.contains("zitat") || s.contains("beleg") { return String(original.prefix(60)) }
            return nullErlaubt ? NSNull() : ""
        }
    }

    private func enumWahl(_ auswahl: [Any], schluessel: String?) -> Any {
        let texte = auswahl.compactMap { $0 as? String }
        if let b = jaNein(fuer: schluessel) {
            if let treffer = texte.first(where: { $0.lowercased() == (b ? "ja" : "nein") || $0.lowercased() == (b ? "true" : "false") }) {
                return treffer
            }
        }
        if let unbekannt = texte.first(where: { ["unbekannt", "unklar", "unsicher"].contains($0.lowercased()) }) {
            return unbekannt
        }
        return auswahl.first ?? NSNull()
    }

    /// Beleg {wert, zitat} mit wörtlichem Zitat aus dem Original (sonst nil = "nicht gesagt").
    private func beleg(schluessel: String?, typ: String?) -> [String: Any]? {
        if typ == "integer" || typ == "number" {
            guard let z = ersteZahl() else { return nil }
            return ["wert": z, "zitat": String(z)]
        }
        guard let b = jaNein(fuer: schluessel), let wort = treffer(fuer: schluessel) else { return nil }
        return ["wert": b, "zitat": wort]
    }

    /// Das gefundene Stichwort in Originalschreibung (damit die Zitatprüfung von TriageCore es findet).
    private func treffer(fuer schluessel: String?) -> String? {
        guard let s = schluessel?.lowercased() else { return nil }
        for (teil, worte) in Self.stichworte where s.contains(teil) {
            for w in worte {
                if let r = original.range(of: w, options: .caseInsensitive) { return String(original[r]) }
            }
        }
        return nil
    }

    private static let stichworte: [String: [String]] = [
        "geh": ["geht", "gehen", "läuft", "laufen", "gehfähig"],
        "blut": ["blutung", "blut"],
        "atm": ["atmet", "atmung", "atem"],
        "puls": ["puls"],
        "befolg": ["befolgt", "reagiert", "drückt"],
    ]

    /// Sehr einfache Heuristik: Schlüsselwort des Felds im Text + Verneinung in der Nähe.
    private func jaNein(fuer schluessel: String?) -> Bool? {
        guard let s = schluessel?.lowercased() else { return nil }
        for (teil, worte) in Self.stichworte where s.contains(teil) {
            guard let wort = worte.first(where: { text.contains($0) }), let r = text.range(of: wort) else { continue }
            let davor = text[text.startIndex..<r.lowerBound].suffix(20)
            let danach = text[r.upperBound...].prefix(15)
            let verneint = ["nicht", "kein", "nein", "no "].contains { davor.contains($0) || danach.contains($0) }
            return !verneint
        }
        return nil
    }

    private func ersteZahl() -> Int? {
        let ziffern = text.split(whereSeparator: { !$0.isNumber })
        return ziffern.first.flatMap { Int($0) }
    }
}
