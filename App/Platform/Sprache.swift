import AVFoundation
import Speech
import TriageCore
import os

/// Unabhängiges Transkript per Apple-Spracherkennung, NUR auf dem Gerät (`requiresOnDeviceRecognition`).
/// Läuft parallel zur Aufnahme (Puffer werden live angehängt). Fehler sind tolerant: Ergebnis nil.
final class Transkription: @unchecked Sendable {
    // Zustand eines Erkennungslaufs, geschützt durch `sperre`.
    private let sperre = NSLock()
    private var erkenner: SFSpeechRecognizer?
    private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    private var aufgabe: SFSpeechRecognitionTask?
    private var bester: String?
    private var fertig: CheckedContinuation<String?, Never>?
    private var abgeschlossen = true

    /// Fragt die Spracherkennungs-Berechtigung an.
    static func erlaubt() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined:
            return await withCheckedContinuation { k in
                SFSpeechRecognizer.requestAuthorization { k.resume(returning: $0 == .authorized) }
            }
        @unknown default: return false
        }
    }

    /// Wählt die Erkennungssprache: zuletzt erkannte Sprache (z. B. "en") → Gerätesprache → de-DE.
    static func locale(fuer sprache: String?) -> Locale {
        var kandidaten: [Locale] = []
        if let sprache, !sprache.isEmpty {
            let unterstuetzt = SFSpeechRecognizer.supportedLocales()
                .filter { $0.language.languageCode?.identifier == sprache }
                .sorted { $0.identifier < $1.identifier }
            // Region des Geräts bevorzugen ("en" + Gerät in DE → en-DE falls vorhanden, sonst z. B. en-AU/en-GB/en-US)
            if let mitRegion = unterstuetzt.first(where: { $0.region?.identifier == Locale.current.region?.identifier }) {
                kandidaten.append(mitRegion)
            }
            kandidaten.append(contentsOf: unterstuetzt)
            kandidaten.append(Locale(identifier: sprache))
        }
        kandidaten.append(Locale.current)
        kandidaten.append(Locale(identifier: "de-DE"))
        for l in kandidaten {
            if let e = SFSpeechRecognizer(locale: l), e.supportsOnDeviceRecognition { return l }
        }
        return Locale(identifier: "de-DE")
    }

    /// Startet eine Erkennung. Gibt false zurück, wenn on-device nicht möglich ist (dann kein Transkript).
    @discardableResult
    func starten(sprache: String?) -> Bool {
        abbrechen()
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return false }
        let loc = Self.locale(fuer: sprache)
        guard let neuerErkenner = SFSpeechRecognizer(locale: loc), neuerErkenner.isAvailable,
              neuerErkenner.supportsOnDeviceRecognition else { return false }
        let neueAnfrage = SFSpeechAudioBufferRecognitionRequest()
        neueAnfrage.requiresOnDeviceRecognition = true   // offline – nie an Apple-Server
        neueAnfrage.shouldReportPartialResults = true
        neueAnfrage.taskHint = .dictation
        // PRÜFEN: contextualStrings mit Fachbegriffen verbessern evtl. die Erkennung – ggf. aus dem Regelwerk füllen.
        neueAnfrage.contextualStrings = ["Radialispuls", "Atemfrequenz", "Blutung", "Puls", "atmet", "Triage"]

        sperre.withLock {
            erkenner = neuerErkenner
            anfrage = neueAnfrage
            bester = nil
            fertig = nil
            abgeschlossen = false
        }
        let neueAufgabe = neuerErkenner.recognitionTask(with: neueAnfrage) { [weak self] ergebnis, fehler in
            guard let self else { return }
            if let ergebnis {
                let text = ergebnis.bestTranscription.formattedString
                if !text.isEmpty { self.sperre.withLock { self.bester = text } }
                if ergebnis.isFinal { self.abschliessen() }
            }
            if fehler != nil { self.abschliessen() }
        }
        sperre.withLock { aufgabe = neueAufgabe }
        return true
    }

    /// Vom Audio-Thread aufgerufen.
    func anhaengen(_ puffer: AVAudioPCMBuffer) {
        let a = sperre.withLock { abgeschlossen ? nil : anfrage }
        a?.append(puffer)
    }

    /// Beendet die Eingabe und wartet (max. `zeitlimit`) auf das Endergebnis.
    func beenden(zeitlimit: Duration = .seconds(3)) async -> String? {
        let (a, schonFertig, text0) = sperre.withLock { (anfrage, abgeschlossen, bester) }
        guard let a else { return nil }
        if schonFertig { return Self.bereinigt(text0) }
        a.endAudio()

        let zeitgeber = Task { [weak self] in
            try? await Task.sleep(for: zeitlimit)
            guard !Task.isCancelled, let self else { return }
            let t = self.sperre.withLock { self.aufgabe }
            t?.finish()
            self.abschliessen()
        }
        let text: String? = await withCheckedContinuation { (k: CheckedContinuation<String?, Never>) in
            let sofort: String?? = sperre.withLock {
                if abgeschlossen { return .some(bester) }
                fertig = k
                return .none
            }
            if let sofort { k.resume(returning: sofort) }
        }
        zeitgeber.cancel()
        return Self.bereinigt(text)
    }

    func abbrechen() {
        let t = sperre.withLock { aufgabe }
        t?.cancel()
        abschliessen()
        sperre.withLock {
            erkenner = nil
            anfrage = nil
            aufgabe = nil
        }
    }

    private func abschliessen() {
        let (k, text): (CheckedContinuation<String?, Never>?, String?) = sperre.withLock {
            if abgeschlossen && fertig == nil { return (nil, nil) }
            abgeschlossen = true
            let k = fertig
            fertig = nil
            return (k, bester)
        }
        k?.resume(returning: text)
    }

    private static func bereinigt(_ t: String?) -> String? {
        let b = t?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (b?.isEmpty ?? true) ? nil : b
    }

    // MARK: Sprache aus der Aufnahme bestimmen

    /// Apple-Spracherkennung kennt nur eine Sprache pro Lauf. Spricht jemand eine andere Sprache als angenommen
    /// (v. a. beim neuen Patienten), wird die Aufnahme nachträglich mit den Kandidaten-Sprachen erkannt, die auf
    /// dem Gerät offline verfügbar sind. Gewählt wird das Ergebnis mit der höchsten Wort-Sicherheit, wobei der Text
    /// auch nach NaturalLanguage zu dieser Sprache passen muss. Nur on-device, nichts verlässt das Gerät.
    static func besteSprache(wav: Data, kandidaten: [String]) async -> (text: String, sprache: String)? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sprachwahl-\(UUID().uuidString).wav")
        guard (try? wav.write(to: url)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        var gesehen = Set<String>()
        var bestes: (text: String, sprache: String, wert: Double)?
        var versuche = 0
        for code in kandidaten {
            guard gesehen.insert(code).inserted, versuche < 6 else { continue }   // höchstens 6 Sprachen (Wartezeit)
            let loc = locale(fuer: code)
            guard Lokalisiert.sprachcode(loc.identifier) == code,
                  let e = SFSpeechRecognizer(locale: loc), e.isAvailable, e.supportsOnDeviceRecognition else { continue }
            versuche += 1
            guard let ergebnis = await erkenneDatei(url: url, erkenner: e) else { continue }
            let text = ergebnis.0
            var wert = ergebnis.1
            if let t = Spracherkennung.textSprache(text) { wert += t.0 == code ? 0.3 * t.1 : -0.3 }
            if bestes == nil || wert > bestes!.wert { bestes = (text, code, wert) }
            if wert >= 1.1 { break }   // sicher erkannt und Text passt zur Sprache: nicht weiter suchen
        }
        return bestes.map { ($0.text, $0.sprache) }
    }

    /// Eine Datei mit einem Erkenner auswerten: (Text, mittlere Wort-Sicherheit 0…1) oder nil.
    private static func erkenneDatei(url: URL, erkenner: SFSpeechRecognizer,
                                     zeitlimit: Duration = .seconds(6)) async -> (String, Double)? {
        let anfrage = SFSpeechURLRecognitionRequest(url: url)
        anfrage.requiresOnDeviceRecognition = true
        anfrage.shouldReportPartialResults = false
        anfrage.taskHint = .dictation
        return await withCheckedContinuation { (k: CheckedContinuation<(String, Double)?, Never>) in
            let einmal = EinmalFortsetzung(k)
            let aufgabe = erkenner.recognitionTask(with: anfrage) { ergebnis, fehler in
                if let ergebnis, ergebnis.isFinal {
                    let segmente = ergebnis.bestTranscription.segments
                    let sicherheit = segmente.isEmpty ? 0
                        : segmente.map { Double($0.confidence) }.reduce(0, +) / Double(segmente.count)
                    let text = ergebnis.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    einmal.fertig(text.isEmpty ? nil : (text, sicherheit))
                } else if fehler != nil {
                    einmal.fertig(nil)
                }
            }
            Task {
                try? await Task.sleep(for: zeitlimit)
                aufgabe.cancel()
                einmal.fertig(nil)
            }
        }
    }
}

/// Setzt eine Continuation genau einmal fort (Ergebnis, Fehler und Zeitlimit können sich überholen).
private final class EinmalFortsetzung: @unchecked Sendable {
    private let sperre = NSLock()
    private var k: CheckedContinuation<(String, Double)?, Never>?
    init(_ k: CheckedContinuation<(String, Double)?, Never>) { self.k = k }
    func fertig(_ wert: (String, Double)?) {
        let kk = sperre.withLock { () -> CheckedContinuation<(String, Double)?, Never>? in
            defer { k = nil }
            return k
        }
        kk?.resume(returning: wert)
    }
}

/// Sprachausgabe der Rückfragen (offline, AVSpeechSynthesizer) in der erkannten Sprache.
@MainActor
final class Sprachausgabe {
    private let synthesizer = AVSpeechSynthesizer()

    func sprechen(_ text: String, sprache: String?) {
        guard !text.isEmpty else { return }
        try? AudioAufnahme.sessionEinrichten()
        synthesizer.stopSpeaking(at: .immediate)
        let aeusserung = AVSpeechUtterance(string: text)
        // PRÜFEN: AVSpeechSynthesisVoice(language:) mit reinem Sprachcode ("en") liefert i. d. R. eine passende Stimme;
        // sonst nil → Systemstimme.
        aeusserung.voice = AVSpeechSynthesisVoice(language: Self.stimmenCode(sprache))
        aeusserung.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(aeusserung)
    }

    func stoppen() { synthesizer.stopSpeaking(at: .immediate) }

    private static func stimmenCode(_ sprache: String?) -> String {
        guard let sprache, !sprache.isEmpty else { return Locale.current.identifier.replacingOccurrences(of: "_", with: "-") }
        if sprache.contains("-") { return sprache }
        let passend = AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(sprache + "-") }
        return passend?.language ?? sprache
    }
}
