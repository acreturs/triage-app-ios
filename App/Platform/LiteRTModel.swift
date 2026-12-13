import Foundation
import os
#if canImport(LiteRTLM)
import LiteRTLM
#endif

/// Gemma-4 E4B (oder ein anderes .litertlm-Modell) auf dem Gerät über Google LiteRT-LM (Swift-API, Early Preview).
///
/// API-Stand: LiteRT-LM v0.20.2 (Quellcode `swift/*.swift` im Tag gelesen):
/// - `EngineConfig(modelPath:backend:visionBackend:audioBackend:maxNumTokens:cacheDir:...) throws`
/// - `Engine` ist ein `actor`: `initialize() throws`, `createConversation(with:) throws -> Conversation`
/// - `Conversation.sendMessage(_:maxOutputTokens:thinkingConfig:responseFormat:...) async throws -> Message`
/// - Constrained Decoding: `ConversationConfig(enableResponseFormat: true)` + `ResponseFormat.json(schema:)`
/// - Audio: `Content.audioData(Data)` (kodierte Audiodatei, z. B. WAV) + `EngineConfig.audioBackend`
///
/// Ablauf: Pro Anfrage wird eine frische `Conversation` mit dem jeweiligen Systemprompt erzeugt
/// (TriageCore schickt den kompletten Stand in jeder Nachricht mit, Verlauf im KV-Cache ist nicht nötig).
final class LiteRTModel: TriageModel, @unchecked Sendable {
    let name: String
    let modellURL: URL
    private let motor: LiteRTMotor
    private let zustand = OSAllocatedUnfairLock(initialState: (audio: true, backend: "–"))

    /// true, solange nicht feststeht, dass das Modell kein Audio kann (wird in `vorbereiten()` geklärt).
    var hoertAudio: Bool { zustand.withLock { $0.audio } }
    /// "GPU (Metal)" oder "CPU" – nach `vorbereiten()` gesetzt, für die Anzeige.
    var aktivesBackend: String { zustand.withLock { $0.backend } }

    init(modellURL: URL) {
        self.modellURL = modellURL
        self.name = LiteRTModel.anzeigename(datei: modellURL.lastPathComponent)
        self.motor = LiteRTMotor(modellPfad: modellURL.path)
    }

    /// "gemma-4-E4B-it-gpu.litertlm" → "Gemma-4 E4B (auf dem Gerät)"
    static func anzeigename(datei: String) -> String {
        let d = datei.lowercased()
        let basis = d.contains("medgemma") ? "MedGemma E4B" : d.contains("e2b") ? "Gemma-4 E2B" : d.contains("gemma-4") ? "Gemma-4 E4B" : datei
        return "\(basis) (auf dem Gerät)"
    }

    func vorbereiten() async throws {
        let (audio, backend) = try await motor.vorbereiten()
        zustand.withLock { $0 = (audio, backend) }
    }

    func antworte(system: String, user: String, audioWAV: Data?, jsonSchema: String?) async throws -> String {
        try await vorbereiten() // harmlos, wenn schon geladen
        return try await motor.antworte(system: system, user: user, audioWAV: hoertAudio ? audioWAV : nil, jsonSchema: jsonSchema)
    }

    /// Gibt Engine und Speicher frei (z. B. bei Speicherwarnung oder Backend-Wechsel).
    func entladen() async { await motor.entladen() }
}

/// Serialisiert alle Zugriffe auf die Engine (eine Anfrage nach der anderen).
actor LiteRTMotor {
    let modellPfad: String
    /// Kontextlänge (Prompt + Antwort). Modellkarte: Benchmarks mit 4096, unterstützt bis 32k.
    /// PRÜFEN: Länge des Systemprompts von TriageCore – bei Abbruch wegen Länge erhöhen (kostet Speicher).
    static let maxTokens = 4096
    static let maxAntwortTokens = 700

    #if canImport(LiteRTLM)
    private var engine: Engine?
    #endif
    private var audioAktiv = false
    private var backendName = "–"
    /// Wird false, sobald Constrained Decoding einmal fehlgeschlagen ist (dann Schema im Prompt).
    private var constrainedOK = true
    /// Wird false, falls das Modell die ThinkingConfig nicht akzeptiert.
    private var denkenSteuern = true

    init(modellPfad: String) { self.modellPfad = modellPfad }

    func entladen() {
        #if canImport(LiteRTLM)
        engine = nil
        #endif
    }

    /// Lädt die Engine. Reihenfolge der Versuche: GPU+Audio, GPU, CPU+Audio, CPU.
    /// Rückgabe: (Audio verfügbar, Backend-Name).
    func vorbereiten() async throws -> (Bool, String) {
        #if canImport(LiteRTLM)
        if engine != nil { return (audioAktiv, backendName) }
        // Läuft schon ein Ladevorgang (Actor-Reentrancy), auf diesen warten statt eine zweite Engine zu bauen.
        if let ladeTask { return try await ladeTask.value }
        let t = Task { try await self.engineLaden() }
        ladeTask = t
        defer { ladeTask = nil }
        return try await t.value
        #else
        throw ModellFehler.keineModellDatei
        #endif
    }

    #if canImport(LiteRTLM)
    private var ladeTask: Task<(Bool, String), Error>?
    #endif

    private func engineLaden() async throws -> (Bool, String) {
        #if canImport(LiteRTLM)
        guard FileManager.default.fileExists(atPath: modellPfad) else { throw ModellFehler.keineModellDatei }

        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("litertlm", isDirectory: true)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)

        let versuche: [(Backend, Bool, String)] = [
            (.gpu, true, "GPU (Metal)"),
            (.gpu, false, "GPU (Metal)"),
            (.cpu(), true, "CPU"),
            (.cpu(), false, "CPU"),
        ]
        var letzterFehler: Error = ModellFehler.nichtVorbereitet
        for (backend, mitAudio, anzeige) in versuche {
            do {
                // PRÜFEN: audioBackend .cpu() wie in der offiziellen Doku; ob .gpu für den Audio-Encoder schneller ist, auf dem Gerät messen.
                let config = try EngineConfig(
                    modelPath: modellPfad,
                    backend: backend,
                    audioBackend: mitAudio ? Backend.cpu() : nil,
                    maxNumTokens: Self.maxTokens,
                    cacheDir: cache.path
                )
                let neu = Engine(engineConfig: config)
                try await neu.initialize()
                engine = neu
                audioAktiv = mitAudio
                backendName = anzeige
                return (mitAudio, anzeige)
            } catch {
                letzterFehler = error
                Logger(subsystem: "de.oneaim.triage", category: "LiteRT")
                    .error("Engine-Init fehlgeschlagen (\(anzeige), Audio \(mitAudio)): \(String(describing: error))")
            }
        }
        throw letzterFehler
        #else
        throw ModellFehler.keineModellDatei
        #endif
    }

    func antworte(system: String, user: String, audioWAV: Data?, jsonSchema: String?) async throws -> String {
        #if canImport(LiteRTLM)
        guard let engine else { throw ModellFehler.nichtVorbereitet }

        if let jsonSchema, constrainedOK {
            do {
                let roh = try await senden(engine: engine, system: system, user: user,
                                           audio: audioWAV, schema: jsonSchema, erzwingen: true)
                return JSONAntwort.extrahieren(roh)
            } catch {
                // PRÜFEN: Falls llguidance das Schema von TriageCore ablehnt (z. B. nicht unterstützte Schlüsselwörter),
                // landen wir hier. Dann dauerhaft auf "Schema im Prompt" umschalten.
                Logger(subsystem: "de.oneaim.triage", category: "LiteRT")
                    .error("Constrained Decoding fehlgeschlagen, Fallback auf Prompt: \(String(describing: error))")
                constrainedOK = false
            }
        }
        let systemMitSchema = jsonSchema.map { system + JSONAntwort.schemaHinweis($0) } ?? system
        let roh: String
        do {
            roh = try await senden(engine: engine, system: systemMitSchema, user: user,
                                   audio: audioWAV, schema: nil, erzwingen: false)
        } catch where denkenSteuern {
            // Letzter Versuch ohne ThinkingConfig (falls das Modell sie ablehnt).
            denkenSteuern = false
            roh = try await senden(engine: engine, system: systemMitSchema, user: user,
                                   audio: audioWAV, schema: nil, erzwingen: false)
        }
        return jsonSchema == nil ? roh.trimmingCharacters(in: .whitespacesAndNewlines) : JSONAntwort.extrahieren(roh)
        #else
        throw ModellFehler.keineModellDatei
        #endif
    }

    #if canImport(LiteRTLM)
    private func senden(engine: Engine, system: String, user: String, audio: Data?,
                        schema: String?, erzwingen: Bool) async throws -> String {
        // Deterministisch: topK 1, Temperatur 0 (Extraktion, keine Kreativität).
        let sampler = try SamplerConfig(topK: 1, topP: 1.0, temperature: 0.0)
        // Denken abschalten (Latenz; kern braucht nur kurze JSON-Antworten). Nachtlauf lief ebenfalls ohne Denken.
        // PRÜFEN: Ob das Modell ohne Denken schlechter extrahiert; dann thinkingTokenBudget z. B. 256.
        let denken = ThinkingConfig(enableThinking: false, thinkingTokenBudget: 0)
        let konfig = ConversationConfig(
            systemMessage: Message(system, role: .system),
            samplerConfig: sampler,
            thinkingConfig: denkenSteuern ? denken : nil,
            enableResponseFormat: erzwingen
        )
        let gespraech = try await engine.createConversation(with: konfig)

        var inhalte: [Content] = []
        if let audio, audioAktiv { inhalte.append(.audioData(audio)) }
        inhalte.append(.text(user))
        let nachricht = Message(contents: inhalte, role: .user)

        var format: ResponseFormat? = nil
        if erzwingen, let schema { format = try ResponseFormat.json(schema: schema) }
        let antwort = try await gespraech.sendMessage(
            nachricht,
            maxOutputTokens: Self.maxAntwortTokens,
            responseFormat: format
        )
        let text = antwort.toString
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ModellFehler.leereAntwort }
        return text
    }
    #endif
}
