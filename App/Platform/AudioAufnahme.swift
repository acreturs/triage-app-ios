import AVFoundation
import os

/// Mikrofon-Aufnahme mit AVAudioEngine → 16 kHz Mono PCM16 WAV (für das Modell).
/// Liefert Pegel (0…1) für die UI und reicht die Original-Puffer an die Spracherkennung weiter.
final class AudioAufnahme: @unchecked Sendable {
    static let zielRate: Double = 16_000

    /// Wird auf dem Audio-Thread aufgerufen (ca. 10–20× pro Sekunde) – selbst auf den MainActor wechseln.
    var pegelBeiAenderung: (@Sendable (Float) -> Void)?
    /// Original-Puffer (Hardware-Format) für SFSpeechAudioBufferRecognitionRequest.
    var pufferWeitergabe: (@Sendable (AVAudioPCMBuffer) -> Void)?

    private let engine = AVAudioEngine()
    private let proben = OSAllocatedUnfairLock(initialState: [Int16]())
    private var konverter: AVAudioConverter?
    private var zwischenFormat: AVAudioFormat?
    private var start: Date?
    private(set) var laeuft = false

    // MARK: Berechtigungen

    /// Fragt das Mikrofon-Recht an (iOS 17: AVAudioApplication).
    static func mikrofonErlaubt() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        case .undetermined: return await AVAudioApplication.requestRecordPermission()
        @unknown default: return false
        }
    }

    /// Audio-Session für Aufnahme + Sprachausgabe über den Lautsprecher.
    static func sessionEinrichten() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
        try s.setActive(true)
    }

    // MARK: Aufnahme

    func starten() throws {
        guard !laeuft else { return }
        try Self.sessionEinrichten()
        proben.withLock { $0.removeAll(keepingCapacity: true) }

        let eingang = engine.inputNode
        let hwFormat = eingang.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            throw NSError(domain: "AudioAufnahme", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Kein Mikrofon verfügbar."])
        }
        // Zwischenformat Float32 16 kHz Mono; die Wandlung nach Int16 machen wir selbst (robuster).
        guard let ziel = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.zielRate,
                                       channels: 1, interleaved: false),
              let konv = AVAudioConverter(from: hwFormat, to: ziel) else {
            throw NSError(domain: "AudioAufnahme", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Audio-Wandler konnte nicht erstellt werden."])
        }
        zwischenFormat = ziel
        konverter = konv

        eingang.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { [weak self] puffer, _ in
            self?.verarbeite(puffer)
        }
        engine.prepare()
        try engine.start()
        start = Date()
        laeuft = true
    }

    /// Stoppt und liefert (WAV-Daten 16 kHz Mono PCM16, Dauer in Sekunden).
    @discardableResult
    func beenden() -> (wav: Data, dauer: TimeInterval) {
        guard laeuft else { return (Self.wav(aus: []), 0) }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        laeuft = false
        let dauer = start.map { Date().timeIntervalSince($0) } ?? 0
        let alle = proben.withLock { $0 }
        pegelBeiAenderung?(0)
        return (Self.wav(aus: alle), dauer)
    }

    private func verarbeite(_ puffer: AVAudioPCMBuffer) {
        pufferWeitergabe?(puffer)

        // Pegel: RMS des ersten Kanals, grob auf 0…1 (dB-Skala −50…0) abgebildet.
        if let kanal = puffer.floatChannelData?[0], puffer.frameLength > 0 {
            var summe: Float = 0
            for i in 0..<Int(puffer.frameLength) { summe += kanal[i] * kanal[i] }
            let rms = sqrt(summe / Float(puffer.frameLength))
            let db = 20 * log10(max(rms, 1e-7))
            pegelBeiAenderung?(max(0, min(1, (db + 50) / 50)))
        }

        guard let konverter, let zwischenFormat else { return }
        let kapazitaet = AVAudioFrameCount(Double(puffer.frameLength) * Self.zielRate / puffer.format.sampleRate) + 32
        guard let aus = AVAudioPCMBuffer(pcmFormat: zwischenFormat, frameCapacity: kapazitaet) else { return }
        let geliefert = Merker()   // Referenz statt var: der Block könnte als @Sendable annotiert sein
        var fehler: NSError?
        _ = konverter.convert(to: aus, error: &fehler) { _, status in
            if geliefert.wert {
                status.pointee = .noDataNow
                return nil
            }
            geliefert.wert = true
            status.pointee = .haveData
            return puffer
        }
        guard fehler == nil, let f = aus.floatChannelData?[0], aus.frameLength > 0 else { return }
        var neu = [Int16](repeating: 0, count: Int(aus.frameLength))
        for i in 0..<Int(aus.frameLength) {
            neu[i] = Int16(max(-1, min(1, f[i])) * Float(Int16.max))
        }
        proben.withLock { $0.append(contentsOf: neu) }
    }

    // MARK: WAV

    /// RIFF/WAVE-Header + PCM16 Little Endian, Mono, 16 kHz.
    static func wav(aus proben: [Int16], rate: Int = Int(zielRate)) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let datenBytes = UInt32(proben.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + datenBytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16)
        u16(1)                       // PCM
        u16(1)                       // Mono
        u32(UInt32(rate))            // Abtastrate
        u32(UInt32(rate * 2))        // Byte-Rate
        u16(2)                       // Block-Align
        u16(16)                      // Bits pro Probe
        d.append(contentsOf: Array("data".utf8)); u32(datenBytes)
        // iOS-Geräte sind Little Endian → Proben direkt anhängen.
        proben.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}

private final class Merker: @unchecked Sendable { var wert = false }
