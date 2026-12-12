import Foundation
import Security

/// Kleiner Keychain-Wrapper für Geheimnisse, die NIE im Code/Repo stehen dürfen
/// (Modal-API-Key, Hugging-Face-Token). Werte werden zur Laufzeit in den Einstellungen eingegeben.
enum Schluesselbund {
    static let modalKey = "modal-api-key"
    static let hfToken = "huggingface-token"

    private static let dienst = "de.oneaim.triage"

    static func lesen(_ konto: String) -> String? {
        let abfrage: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var ergebnis: CFTypeRef?
        let status = SecItemCopyMatching(abfrage as CFDictionary, &ergebnis)
        guard status == errSecSuccess, let daten = ergebnis as? Data else { return nil }
        let text = String(data: daten, encoding: .utf8)
        return (text?.isEmpty ?? true) ? nil : text
    }

    /// Speichert den Wert; leerer/nil-Wert löscht den Eintrag.
    @discardableResult
    static func speichern(_ wert: String?, fuer konto: String) -> Bool {
        let basis: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
        ]
        SecItemDelete(basis as CFDictionary)
        guard let wert, !wert.isEmpty else { return true }
        var neu = basis
        neu[kSecValueData as String] = Data(wert.utf8)
        neu[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(neu as CFDictionary, nil) == errSecSuccess
    }
}
