import Foundation
import NaturalLanguage
import TriageCore

/// Spracherkennung auf dem Gerät (ohne Modellaufruf). kern lässt das Modell nur extrahieren; die Sprache
/// des Gesprächs (für Rückfrage, Übersetzung, Vorlesen) bestimmt die App selbst.
enum Spracherkennung {
    /// ISO-Code ("de", "en", "tr" …) oder nil, wenn der Text zu kurz/unsicher ist.
    static func erkenne(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.split(separator: " ").count >= 3 else { return nil }
        let r = NLLanguageRecognizer()
        r.processString(t)
        guard let (sprache, p) = r.languageHypotheses(withMaximum: 1).first, p >= 0.6 else { return nil }
        return Lokalisiert.sprachcode(sprache.rawValue)
    }
}
