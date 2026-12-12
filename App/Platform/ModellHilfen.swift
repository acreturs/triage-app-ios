import Foundation

/// Fehler der Modell-Backends (deutsch, direkt in der UI anzeigbar).
enum ModellFehler: LocalizedError {
    case keineModellDatei
    case nichtVorbereitet
    case leereAntwort
    case keinAPIKey
    case ungueltigeURL(String)
    case server(status: Int, text: String)
    case unbekannteAntwort(String)

    var errorDescription: String? {
        switch self {
        case .keineModellDatei: return "Keine Modelldatei (.litertlm) gefunden."
        case .nichtVorbereitet: return "Modell ist nicht geladen."
        case .leereAntwort: return "Das Modell hat nichts geantwortet."
        case .keinAPIKey: return "Kein Modal-API-Key hinterlegt (Einstellungen)."
        case .ungueltigeURL(let u): return "Ungültige Server-Adresse: \(u)"
        case .server(let status, let text): return "Server-Fehler \(status): \(text.prefix(300))"
        case .unbekannteAntwort(let t): return "Unerwartete Server-Antwort: \(t.prefix(300))"
        }
    }
}

/// Robuste Extraktion von JSON aus Modellantworten (falls kein Constrained Decoding greift):
/// entfernt ```json-Zäune, Denk-Blöcke und Text vor/nach dem äußersten Objekt.
enum JSONAntwort {
    static func extrahieren(_ roh: String) -> String {
        var text = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        // Denk-Abschnitte mancher Modelle entfernen
        for (anfang, ende) in [("<think>", "</think>"), ("<thought>", "</thought>")] {
            while let a = text.range(of: anfang), let e = text.range(of: ende, range: a.upperBound..<text.endIndex) {
                text.removeSubrange(a.lowerBound..<e.upperBound)
            }
        }
        // Markdown-Code-Zaun
        if let start = text.range(of: "```") {
            let nachStart = text[start.upperBound...]
            let ohneSprache = nachStart.drop(while: { $0 != "\n" })
            if let ende = ohneSprache.range(of: "```") {
                text = String(ohneSprache[..<ende.lowerBound])
            }
        }
        // Äußerstes {...} mit Klammerzählung (Strings beachten)
        guard let erste = text.firstIndex(of: "{") else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        var tiefe = 0
        var inString = false
        var escape = false
        var i = erste
        while i < text.endIndex {
            let c = text[i]
            if inString {
                if escape { escape = false }
                else if c == "\\" { escape = true }
                else if c == "\"" { inString = false }
            } else {
                if c == "\"" { inString = true }
                else if c == "{" { tiefe += 1 }
                else if c == "}" {
                    tiefe -= 1
                    if tiefe == 0 { return String(text[erste...i]) }
                }
            }
            i = text.index(after: i)
        }
        // Abgeschnitten: Rest zurückgeben, TriageCore entscheidet
        return String(text[erste...])
    }

    /// Hängt das Schema an den Systemprompt, wenn das Backend es nicht erzwingen kann.
    static func schemaHinweis(_ schema: String) -> String {
        """


        Antworte AUSSCHLIESSLICH mit einem einzigen JSON-Objekt (kein Markdown, kein Text davor oder danach), \
        das genau diesem JSON-Schema entspricht:
        \(schema)
        """
    }
}
