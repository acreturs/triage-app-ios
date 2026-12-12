import Foundation
import Observation
import TriageCore

/// Globaler App-Zustand (in der SwiftUI-Umgebung: `@Environment(AppZustand.self)`).
@MainActor @Observable
final class AppZustand {
    var modelle: ModellVerwaltung
    /// Alle Regelwerke aus dem Bundle-Ordner `Rules/` (`Regelwerk.id` = Dateiname ohne .json = `Einsatz.regelwerkID`).
    var regelwerke: [Regelwerk]
    /// Regelwerke, die nicht geladen werden konnten (Dateiname → Fehlermeldung), für die Anzeige.
    private(set) var regelwerkFehler: [String: String] = [:]

    init(modelle: ModellVerwaltung? = nil, regelwerke: [Regelwerk]? = nil) {
        self.modelle = modelle ?? ModellVerwaltung()
        if let regelwerke {
            self.regelwerke = regelwerke
        } else {
            let (geladen, fehler) = Self.regelwerkeLaden()
            self.regelwerke = geladen
            self.regelwerkFehler = fehler
        }
    }

    /// Neues Modell-Objekt für eine Sitzung (Gerätemodell wird intern wiederverwendet).
    func modellFuerSitzung() -> any TriageModel {
        modelle.aktivesModell()
    }

    /// Lädt alle `Rules/*.json` aus dem App-Bundle (Ordner-Referenz, siehe project.yml).
    nonisolated static func regelwerkeLaden(bundle: Bundle = .main) -> ([Regelwerk], [String: String]) {
        var urls: [URL] = []
        if let ordner = bundle.url(forResource: "Rules", withExtension: nil),
           let inhalt = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil) {
            urls = inhalt.filter { $0.pathExtension.lowercased() == "json" }
        } else {
            // Rückfall, falls die Dateien flach im Bundle liegen
            urls = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        }
        var ergebnis: [Regelwerk] = []
        var fehler: [String: String] = [:]
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                ergebnis.append(try Regelwerk.laden(url: url))
            } catch {
                fehler[url.lastPathComponent] = String(describing: error)
            }
        }
        return (ergebnis, fehler)
    }
}
