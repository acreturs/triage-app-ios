import Foundation
import NaturalLanguage
import TriageCore

/// Spracherkennung auf dem Gerät (ohne Modellaufruf). kern lässt das Modell nur extrahieren; die Sprache
/// des Gesprächs (für Rückfrage, Übersetzung, Vorlesen) bestimmt die App selbst.
/// Gleiche Regeln wie im Lab (triage-app/core/triage_core/sprache.py):
/// Kurzantworten („tak“, „nö“) und englische Fachbegriffe wechseln die Sprache eines Patienten nicht.
enum Spracherkennung {
    /// Sprachen mit fest hinterlegten Rückfragen (Rueckfragen.swift).
    static let hinterlegt = ["de", "en", "pl", "it", "fr", "es", "pt", "tr", "ru", "uk", "ar", "fa"]
    /// Weitere erkennbare Sprachen; Rückfrage dann per Modell-Übersetzung.
    static let weitere = ["nl", "ro", "cs", "sk", "hr", "bg", "el", "sv", "da", "nb", "fi", "hu", "he", "hi", "ur", "vi", "zh", "ja", "ko"]

    /// Sprachfamilien mit gleicher Schrift: innerhalb wird nicht gewechselt (ar ↔ fa, ru ↔ uk).
    private static let familie: [String: String] = ["ar": "arab", "fa": "arab", "ru": "kyr", "uk": "kyr"]

    /// (ISO-Code, Sicherheit) aus dem Text allein, nil wenn zu kurz/unsicher.
    static func textSprache(_ text: String) -> (String, Double)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.split(separator: " ").count >= 3 else { return nil }
        let r = NLLanguageRecognizer()
        r.languageConstraints = (hinterlegt + weitere).map { NLLanguage(rawValue: $0) }
        r.processString(t)
        guard let top = r.languageHypotheses(withMaximum: 1).first, top.value >= 0.5,
              let code = Lokalisiert.sprachcode(top.key.rawValue) else { return nil }
        return (code, top.value)
    }

    /// Sprache dieser Äußerung; `vorher` = bisherige Sprache des Patienten.
    /// Gibt nil zurück, wenn nichts erkannt wurde und es keine vorige Sprache gibt.
    static func erkenne(_ text: String, vorher: String? = nil) -> String? {
        guard let erkannt = textSprache(text) else { return vorher }
        let (neu, p) = erkannt
        guard let vorher, neu != vorher else { return neu }
        if let f = familie[neu], f == familie[vorher] { return vorher }
        let lang = text.split(separator: " ").count >= 5
        return (p >= 0.9 && lang) ? neu : vorher
    }
}
