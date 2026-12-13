import Foundation
import Observation
import os

/// Welches Modell-Backend die Sitzungen benutzen.
enum ModellBackend: String, CaseIterable, Identifiable, Codable {
    case geraet, modal, attrappe
    var id: String { rawValue }
    var anzeigename: String {
        switch self {
        case .geraet: return "Auf dem Gerät (Gemma-4 E4B)"
        case .modal: return "Modal-Server (Test, braucht Netz)"
        case .attrappe: return "Attrappe (ohne Modell)"
        }
    }
}

/// Modellverwaltung (Meilenstein 1): Modelldatei finden/importieren/herunterladen, Backend wählen,
/// Modell laden mit Zeitmessung und Test-Anfrage mit Antwortzeit.
///
/// UI-Nutzung (Einstellungen):
/// - `backend` (Picker), `modellDateien`, `gewaehlteDatei`, `modellGroesse`, `speicherFrei`
/// - `.fileImporter(...) { url in Task { await modelle.importieren(von: url) } }`
/// - `hfTokenSetzen(_:)` + `herunterladen()`, `abbrechen()`, `fortschritt` (0…1), `taetigkeit`
/// - `initialisierenUndTesten()` → `ladezeit`, `antwortzeit`, `testAntwort`, `fehler`
/// - Modal: `modalBasisURL`, `modalModell`, `modalAudio`, `modalKeySetzen(_:)`, `modalKeyVorhanden`
@MainActor @Observable
final class ModellVerwaltung {
    /// Gemma-4 E4B (Gewinner des Nachtlaufs 12./13.12.2026, Methode „kern“). Repo ist nicht gesperrt: kein Token nötig.
    /// Alternative im selben Repo: gemma-4-E4B-it-gpu.litertlm (3,3 GB, nur GPU) – per Import in die App kopieren.
    nonisolated static let standardDateiname = "gemma-4-E4B-it.litertlm"
    nonisolated static let hfRepo = "litert-community/gemma-4-E4B-it-litert-lm"
    nonisolated static let hfSeite = URL(string: "https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm")!
    nonisolated static var hfDownloadURL: URL {
        URL(string: "https://huggingface.co/\(hfRepo)/resolve/main/\(standardDateiname)?download=true")!
    }
    /// Ungefähre Größe (3,66 GB) für Platzprüfung und Fortschritt, falls der Server keine Länge meldet.
    nonisolated static let erwarteteGroesse: Int64 = 3_660_000_000

    // MARK: Einstellungen (in UserDefaults gespeichert)

    var backend: ModellBackend {
        didSet { UserDefaults.standard.set(backend.rawValue, forKey: "backend") }
    }
    var modalBasisURL: String {
        didSet { UserDefaults.standard.set(modalBasisURL, forKey: "modalBasisURL") }
    }
    var modalModell: String {
        didSet { UserDefaults.standard.set(modalModell, forKey: "modalModell") }
    }
    /// Audio an den Modal-Server mitschicken (Gemma-4 E4B kann Audio; kern nutzt es nur ohne Transkript).
    var modalAudio: Bool {
        didSet { UserDefaults.standard.set(modalAudio, forKey: "modalAudio") }
    }
    /// Gewählte Modelldatei (falls mehrere .litertlm in Documents liegen).
    var gewaehlteDatei: URL? = nil {
        didSet {
            UserDefaults.standard.set(gewaehlteDatei?.lastPathComponent, forKey: "modellDatei")
            if oldValue != gewaehlteDatei { geraetModell = nil; geladen = false; ladezeit = nil; antwortzeit = nil }
            groesseAktualisieren()
        }
    }

    // MARK: Status (nur lesen)

    private(set) var modellDateien: [URL] = []
    private(set) var modellGroesse: Int64? = nil
    private(set) var speicherFrei: Int64? = nil
    /// Für die App noch verfügbarer Arbeitsspeicher (Bytes), nur auf dem Gerät aussagekräftig.
    private(set) var arbeitsspeicherFrei: Int? = nil
    /// 0…1 bei Import/Download, sonst nil.
    private(set) var fortschritt: Double? = nil
    /// Was gerade passiert ("Importiere …", "Lade Modell …"), nil = nichts.
    private(set) var taetigkeit: String? = nil
    private(set) var geladen = false
    private(set) var ladezeit: TimeInterval? = nil
    private(set) var antwortzeit: TimeInterval? = nil
    private(set) var testAntwort: String? = nil
    private(set) var fehler: String? = nil
    /// z. B. "GPU (Metal)" / "CPU", nach dem Laden.
    private(set) var geraetBackend: String? = nil
    private(set) var geraetHoertAudio: Bool? = nil
    private(set) var modalKeyVorhanden = false
    private(set) var hfTokenVorhanden = false

    var beschaeftigt: Bool { taetigkeit != nil }

    /// Kurzer Statustext für die Anzeige.
    var statusText: String {
        if let taetigkeit { return taetigkeit }
        if let fehler { return "Fehler: \(fehler)" }
        switch backend {
        case .attrappe: return "Attrappe aktiv"
        case .modal: return modalKeyVorhanden ? "Modal bereit" : "Kein Modal-API-Key"
        case .geraet:
            if gewaehlteDatei == nil { return "Kein Modell auf dem Gerät" }
            if let ladezeit, geladen { return "Modell geladen in \(Self.sekunden(ladezeit))" }
            return "Modell vorhanden, nicht geladen"
        }
    }

    @ObservationIgnored private var geraetModell: LiteRTModel? = nil
    @ObservationIgnored private var laufenderTask: Task<Void, Never>? = nil
    @ObservationIgnored private var download: HFDownload? = nil

    init() {
        let d = UserDefaults.standard
        backend = ModellBackend(rawValue: d.string(forKey: "backend") ?? "") ?? .attrappe
        modalBasisURL = d.string(forKey: "modalBasisURL") ?? ModalModel.standardBasisURL
        // Altes Standardmodell (MedGemma) auf das neue (Gemma-4 E4B, Nachtlauf) umstellen; eigene Eingaben bleiben.
        let gespeichert = d.string(forKey: "modalModell")
        modalModell = (gespeichert == nil || gespeichert == "medgemma-e4b") ? ModalModel.standardModell : gespeichert!
        modalAudio = d.object(forKey: "modalAudio") as? Bool ?? true
        aktualisieren()
        // Erster Start: liegt schon ein Modell da, gleich das Gerätemodell benutzen.
        if d.string(forKey: "backend") == nil, gewaehlteDatei != nil { backend = .geraet }
    }

    // MARK: Dateien

    nonisolated static var dokumente: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    /// Sucht .litertlm in Documents (inkl. Inbox), wählt die zuletzt gewählte oder die Standarddatei.
    func aktualisieren() {
        let fm = FileManager.default
        var gefunden: [URL] = []
        for ordner in [Self.dokumente, Self.dokumente.appendingPathComponent("Inbox")] {
            let inhalt = (try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            gefunden += inhalt.filter { $0.pathExtension.lowercased() == "litertlm" }
        }
        modellDateien = gefunden.sorted { $0.lastPathComponent < $1.lastPathComponent }

        let gemerkt = UserDefaults.standard.string(forKey: "modellDatei")
        let neu = modellDateien.first(where: { $0.lastPathComponent == gemerkt })
            ?? modellDateien.first(where: { $0.lastPathComponent == Self.standardDateiname })
            ?? modellDateien.first
        if neu != gewaehlteDatei { gewaehlteDatei = neu }
        groesseAktualisieren()
        modalKeyVorhanden = Schluesselbund.lesen(Schluesselbund.modalKey) != nil
        hfTokenVorhanden = Schluesselbund.lesen(Schluesselbund.hfToken) != nil
    }

    private func groesseAktualisieren() {
        if let url = gewaehlteDatei,
           let attr = try? FileManager.default.attributesOfItem(atPath: url.path),
           let g = attr[.size] as? NSNumber {
            modellGroesse = g.int64Value
        } else {
            modellGroesse = nil
        }
        let werte = try? Self.dokumente.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        speicherFrei = werte?.volumeAvailableCapacityForImportantUsage
        #if os(iOS) && !targetEnvironment(simulator)
        // PRÜFEN: os_proc_available_memory() aus <os/proc.h>, sollte über `import os` verfügbar sein (iOS 13+).
        arbeitsspeicherFrei = Int(os_proc_available_memory())
        #endif
    }

    /// Kopiert eine per fileImporter gewählte Datei nach Documents (mit Fortschritt).
    func importieren(von quelle: URL) async {
        guard !beschaeftigt else { return }
        fehler = nil
        let zugriff = quelle.startAccessingSecurityScopedResource()
        defer { if zugriff { quelle.stopAccessingSecurityScopedResource() } }

        let ziel = Self.dokumente.appendingPathComponent(quelle.lastPathComponent)
        if quelle.standardizedFileURL == ziel.standardizedFileURL {
            aktualisieren(); gewaehlteDatei = ziel; return
        }
        let gesamt = ((try? FileManager.default.attributesOfItem(atPath: quelle.path))?[.size] as? NSNumber)?.int64Value ?? 0
        if let frei = speicherFrei, gesamt > 0, frei < gesamt + 200_000_000 {
            fehler = "Zu wenig Speicher frei (\(Self.groesse(frei)) frei, \(Self.groesse(gesamt)) nötig)."
            return
        }
        taetigkeit = "Importiere \(quelle.lastPathComponent) …"
        fortschritt = 0
        defer { taetigkeit = nil; fortschritt = nil }

        do {
            let melden: @Sendable (Double) -> Void = { [weak self] anteil in
                Task { @MainActor in self?.fortschritt = anteil }
            }
            try await Task.detached(priority: .userInitiated) {
                try ModellVerwaltung.kopieren(von: quelle, nach: ziel, gesamt: gesamt, fortschritt: melden)
            }.value
            Self.vomBackupAusnehmen(ziel)
            aktualisieren()
            gewaehlteDatei = ziel
            backend = .geraet
        } catch {
            fehler = "Import fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    /// Kopiert in 8-MB-Blöcken in eine temporäre Datei und benennt am Ende um.
    nonisolated private static func kopieren(von quelle: URL, nach ziel: URL, gesamt: Int64,
                                             fortschritt: @escaping @Sendable (Double) -> Void) throws {
        let fm = FileManager.default
        let teil = ziel.appendingPathExtension("teil")
        try? fm.removeItem(at: teil)
        fm.createFile(atPath: teil.path, contents: nil)
        let lesen = try FileHandle(forReadingFrom: quelle)
        let schreiben = try FileHandle(forWritingTo: teil)
        defer { try? lesen.close(); try? schreiben.close() }
        var kopiert: Int64 = 0
        var letzteMeldung = Date.distantPast
        while true {
            try Task.checkCancellation()
            let block = try autoreleasepool { try lesen.read(upToCount: 8 * 1024 * 1024) }
            guard let block, !block.isEmpty else { break }
            try schreiben.write(contentsOf: block)
            kopiert += Int64(block.count)
            if gesamt > 0, Date().timeIntervalSince(letzteMeldung) > 0.2 {
                letzteMeldung = Date()
                fortschritt(min(1, Double(kopiert) / Double(gesamt)))
            }
        }
        try schreiben.close()
        try? fm.removeItem(at: ziel)
        try fm.moveItem(at: teil, to: ziel)
    }

    nonisolated private static func vomBackupAusnehmen(_ url: URL) {
        var u = url
        var werte = URLResourceValues()
        werte.isExcludedFromBackup = true
        try? u.setResourceValues(werte)
    }

    func loeschen(_ url: URL) {
        if url == gewaehlteDatei { geraetModell = nil; geladen = false }
        try? FileManager.default.removeItem(at: url)
        aktualisieren()
    }

    // MARK: Schlüssel (nur Keychain)

    func modalKeySetzen(_ key: String) {
        Schluesselbund.speichern(key.trimmingCharacters(in: .whitespacesAndNewlines), fuer: Schluesselbund.modalKey)
        modalKeyVorhanden = Schluesselbund.lesen(Schluesselbund.modalKey) != nil
    }

    func hfTokenSetzen(_ token: String) {
        Schluesselbund.speichern(token.trimmingCharacters(in: .whitespacesAndNewlines), fuer: Schluesselbund.hfToken)
        hfTokenVorhanden = Schluesselbund.lesen(Schluesselbund.hfToken) != nil
    }

    // MARK: Download von Hugging Face

    /// Lädt das Modell von Hugging Face (braucht HF-Token und akzeptierte Lizenz auf der Modellseite).
    func herunterladen() async {
        guard !beschaeftigt else { return }
        fehler = nil
        // Gemma-4-Repo von litert-community ist frei; ein Token wird nur mitgeschickt, wenn einer hinterlegt ist.
        let token = Schluesselbund.lesen(Schluesselbund.hfToken)
        groesseAktualisieren()
        if let frei = speicherFrei, frei < Self.erwarteteGroesse + 300_000_000 {
            fehler = "Zu wenig Speicher frei (\(Self.groesse(frei)) frei, ca. \(Self.groesse(Self.erwarteteGroesse)) nötig)."
            return
        }
        let ziel = Self.dokumente.appendingPathComponent(Self.standardDateiname)
        taetigkeit = "Lade Modell herunter …"
        fortschritt = 0
        defer { taetigkeit = nil; fortschritt = nil; download = nil }

        let dl = HFDownload(ziel: ziel) { [weak self] anteil in
            Task { @MainActor in self?.fortschritt = anteil }
        }
        download = dl
        do {
            try await dl.starten(url: Self.hfDownloadURL, token: token)
            Self.vomBackupAusnehmen(ziel)
            aktualisieren()
            gewaehlteDatei = ziel
            backend = .geraet
        } catch is CancellationError {
            fehler = "Download abgebrochen."
        } catch {
            fehler = error.localizedDescription
        }
    }

    /// Bricht Download oder Laden ab (Import läuft bis zum Ende).
    func abbrechen() {
        download?.abbrechen()
        laufenderTask?.cancel()
    }

    // MARK: Modell für Sitzungen

    /// Liefert das Modell des aktiven Backends. Das Gerätemodell wird zwischengespeichert (Laden dauert).
    func aktivesModell() -> any TriageModel {
        switch backend {
        case .attrappe:
            return AttrappeModel()
        case .modal:
            return ModalModel(basisURL: modalBasisURL, modell: modalModell, hoertAudio: modalAudio)
        case .geraet:
            if let geraetModell { return geraetModell }
            guard let url = gewaehlteDatei else {
                fehler = "Kein Modell auf dem Gerät – Attrappe wird benutzt."
                return AttrappeModel()
            }
            let m = LiteRTModel(modellURL: url)
            geraetModell = m
            return m
        }
    }

    // MARK: Meilenstein 1: Laden + Test

    /// Lädt das aktive Modell (Zeit → `ladezeit`) und schickt eine kleine Test-Anfrage mit JSON-Schema
    /// (Zeit → `antwortzeit`, Text → `testAntwort`).
    func initialisierenUndTesten() async {
        guard !beschaeftigt else { return }
        fehler = nil
        testAntwort = nil
        antwortzeit = nil
        let modell = aktivesModell()
        let uhr = ContinuousClock()

        taetigkeit = "Lade Modell …"
        do {
            let dauer = try await uhr.measure { try await modell.vorbereiten() }
            ladezeit = Self.alsSekunden(dauer)
            geladen = true
            if let m = modell as? LiteRTModel {
                geraetBackend = m.aktivesBackend
                geraetHoertAudio = m.hoertAudio
            }
        } catch {
            taetigkeit = nil
            fehler = "Laden fehlgeschlagen: \(error.localizedDescription)"
            groesseAktualisieren()
            return
        }

        taetigkeit = "Test-Anfrage …"
        let schema = #"{"type":"object","properties":{"atmet":{"type":["boolean","null"]},"atemfrequenz":{"type":["integer","null"]}},"required":["atmet","atemfrequenz"]}"#
        do {
            var antwort = ""
            let dauer = try await uhr.measure {
                antwort = try await modell.antworte(
                    system: "Du extrahierst Befunde aus Funksprüchen von Rettungskräften als JSON.",
                    user: "Gesagt: Patient atmet, Atemfrequenz etwa 24 pro Minute.",
                    audioWAV: nil, jsonSchema: schema)
            }
            antwortzeit = Self.alsSekunden(dauer)
            testAntwort = antwort
        } catch {
            fehler = "Test-Anfrage fehlgeschlagen: \(error.localizedDescription)"
        }
        taetigkeit = nil
        groesseAktualisieren()
    }

    /// Gerätemodell aus dem Speicher werfen (z. B. nach Speicherwarnung).
    func entladen() async {
        await geraetModell?.entladen()
        geraetModell = nil
        geladen = false
    }

    // MARK: Formatierung

    nonisolated static func alsSekunden(_ d: Duration) -> TimeInterval {
        let c = d.components
        return TimeInterval(c.seconds) + TimeInterval(c.attoseconds) / 1e18
    }

    nonisolated static func sekunden(_ t: TimeInterval) -> String {
        String(format: "%.1f s", t)
    }

    nonisolated static func groesse(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Download mit Fortschritt

/// URLSession-Download mit Fortschritt (Vordergrund, kein Hintergrund-Download).
/// Entfernt den Authorization-Header bei Weiterleitung auf einen fremden Host (HF → CDN mit signierter URL).
private final class HFDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let ziel: URL
    private let fortschritt: @Sendable (Double) -> Void
    private let sperre = NSLock()
    private var fortsetzung: CheckedContinuation<Void, Error>?
    private var dateiFehler: Error?
    private var session: URLSession?
    private var aufgabe: URLSessionDownloadTask?
    private var letzteMeldung = Date.distantPast

    init(ziel: URL, fortschritt: @escaping @Sendable (Double) -> Void) {
        self.ziel = ziel
        self.fortschritt = fortschritt
    }

    func starten(url: URL, token: String?) async throws {
        var anfrage = URLRequest(url: url)
        if let token { anfrage.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let konfig = URLSessionConfiguration.default
        konfig.timeoutIntervalForRequest = 120
        konfig.timeoutIntervalForResource = 6 * 3600
        let s = URLSession(configuration: konfig, delegate: self, delegateQueue: nil)
        let t = s.downloadTask(with: anfrage)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
                sperre.withLock {
                    fortsetzung = k
                    session = s
                    aufgabe = t
                }
                t.resume()
            }
        } onCancel: {
            t.cancel()
        }
        s.finishTasksAndInvalidate()
    }

    func abbrechen() {
        let t = sperre.withLock { aufgabe }
        t?.cancel()
    }

    // Fortschritt
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard Date().timeIntervalSince(letzteMeldung) > 0.25 else { return }
        letzteMeldung = Date()
        let gesamt = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : ModellVerwaltung.erwarteteGroesse
        fortschritt(min(1, Double(totalBytesWritten) / Double(gesamt)))
    }

    // Datei muss hier synchron verschoben werden, danach löscht das System die temporäre Datei.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text: String
            switch status {
            case 401: text = "Hugging-Face-Token ungültig (401)."
            case 403: text = "Kein Zugriff (403): Lizenz auf der Modellseite akzeptieren und Token mit Leserecht verwenden."
            case 404: text = "Modelldatei nicht gefunden (404)."
            default: text = "Download fehlgeschlagen (HTTP \(status))."
            }
            dateiFehler = NSError(domain: "HFDownload", code: status, userInfo: [NSLocalizedDescriptionKey: text])
            return
        }
        do {
            let fm = FileManager.default
            try? fm.removeItem(at: ziel)
            try fm.moveItem(at: location, to: ziel)
        } catch {
            dateiFehler = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let k = sperre.withLock { () -> CheckedContinuation<Void, Error>? in
            let k = fortsetzung
            fortsetzung = nil
            return k
        }
        if let e = error as? URLError, e.code == .cancelled {
            k?.resume(throwing: CancellationError())
        } else if let error {
            k?.resume(throwing: error)
        } else if let dateiFehler {
            k?.resume(throwing: dateiFehler)
        } else {
            k?.resume()
        }
    }

    // Bei Weiterleitung auf anderen Host keinen Token mitschicken (signierte CDN-URLs lehnen das ab).
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var neu = request
        if request.url?.host != task.originalRequest?.url?.host {
            neu.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(neu)
    }
}
