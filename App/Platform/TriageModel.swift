import Foundation

/// Gemeinsame Schnittstelle für alle Modell-Backends (on-device LiteRT-LM, Modal-Server, Attrappe).
/// VERTRAG – nicht ohne Absprache ändern: UI und TriageCore-Ablauf hängen daran.
public protocol TriageModel: Sendable {
    /// Anzeigename, z. B. "MedGemma 2 E4B (auf dem Gerät)".
    var name: String { get }
    /// true, wenn das Modell Audio direkt verarbeiten kann.
    var hoertAudio: Bool { get }
    /// Lädt/initialisiert das Modell (kann Sekunden dauern). Mehrfachaufruf ist harmlos.
    func vorbereiten() async throws
    /// Eine Anfrage. `jsonSchema` (JSON-Text) erzwingt das Antwortformat, falls das Backend es kann.
    /// `audioWAV`: 16 kHz Mono WAV der aktuellen Äußerung (optional).
    func antworte(system: String, user: String, audioWAV: Data?, jsonSchema: String?) async throws -> String
}
