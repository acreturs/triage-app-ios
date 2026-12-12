import Foundation

/// Entwicklungs-Backend: dasselbe Modell (MedGemma E4B) auf einem Modal-Server, damit man die App
/// ohne 4,7-GB-Modell auf dem Gerät testen kann. Braucht Netz und einen API-Key (Keychain, nie im Code).
///
/// POST {basis}/chat, Header `Authorization: Bearer <key>`
/// Body: {model, system, user, audio_b64?, json_schema? (Objekt), max_tokens} → {content, cost_usd}
final class ModalModel: TriageModel, @unchecked Sendable {
    static let standardBasisURL = "https://acreturs--triage-lab-api.modal.run"
    static let standardModell = "medgemma-e4b"

    let name: String
    let hoertAudio: Bool
    private let basisURL: String
    private let modell: String
    private let apiKey: String?
    private let session: URLSession
    private let weiterleitung: Weiterleitung

    /// - Parameter apiKey: nil → wird bei jeder Anfrage aus dem Keychain gelesen.
    init(basisURL: String = ModalModel.standardBasisURL,
         modell: String = ModalModel.standardModell,
         apiKey: String? = nil,
         hoertAudio: Bool = true) {
        self.basisURL = basisURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        self.modell = modell
        self.apiKey = apiKey
        self.hoertAudio = hoertAudio
        self.name = "\(modell) (Modal-Server)"
        let konfig = URLSessionConfiguration.ephemeral
        konfig.timeoutIntervalForRequest = 300
        konfig.timeoutIntervalForResource = 600
        konfig.waitsForConnectivity = false
        let weiterleitung = Weiterleitung()
        self.weiterleitung = weiterleitung
        self.session = URLSession(configuration: konfig, delegate: weiterleitung, delegateQueue: nil)
    }

    func vorbereiten() async throws {
        // Nichts zu laden; nur prüfen, ob ein Key da ist.
        guard schluessel() != nil else { throw ModellFehler.keinAPIKey }
    }

    private func schluessel() -> String? { apiKey ?? Schluesselbund.lesen(Schluesselbund.modalKey) }

    func antworte(system: String, user: String, audioWAV: Data?, jsonSchema: String?) async throws -> String {
        guard let key = schluessel() else { throw ModellFehler.keinAPIKey }
        guard let url = URL(string: basisURL + "/chat") else { throw ModellFehler.ungueltigeURL(basisURL) }

        var body: [String: Any] = [
            "model": modell,
            "system": system,
            "user": user,
            "max_tokens": 700,
        ]
        if hoertAudio, let audioWAV { body["audio_b64"] = audioWAV.base64EncodedString() }
        if let jsonSchema,
           let daten = jsonSchema.data(using: .utf8),
           let objekt = try? JSONSerialization.jsonObject(with: daten) {
            body["json_schema"] = objekt
        }

        var anfrage = URLRequest(url: url, timeoutInterval: 300)
        anfrage.httpMethod = "POST"
        anfrage.setValue("application/json", forHTTPHeaderField: "Content-Type")
        anfrage.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        anfrage.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (daten, antwort) = try await session.data(for: anfrage)
        let status = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: daten, encoding: .utf8) ?? ""
        guard (200..<300).contains(status) else { throw ModellFehler.server(status: status, text: text) }

        guard let json = try? JSONSerialization.jsonObject(with: daten) as? [String: Any],
              let inhalt = json["content"] as? String else {
            throw ModellFehler.unbekannteAntwort(text)
        }
        if let kosten = json["cost_usd"] as? Double {
            print("Modal: Kosten \(kosten) USD")
        }
        return jsonSchema == nil ? inhalt.trimmingCharacters(in: .whitespacesAndNewlines) : JSONAntwort.extrahieren(inhalt)
    }
}

/// Modal antwortet bei langen Anfragen (> ~150 s) mit 303 auf eine Ergebnis-URL.
/// URLSession folgt Weiterleitungen selbst (303 → GET); wir setzen den Bearer-Header sicherheitshalber erneut,
/// aber nur, wenn das Ziel auf demselben Host liegt.
private final class Weiterleitung: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var neu = request
        if let alt = task.originalRequest,
           alt.url?.host == request.url?.host,
           let auth = alt.value(forHTTPHeaderField: "Authorization") {
            neu.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        // PRÜFEN: Modal erwartet auf der Ergebnis-URL ein GET – URLSession macht aus 303 automatisch GET ohne Body.
        completionHandler(neu)
    }
}
