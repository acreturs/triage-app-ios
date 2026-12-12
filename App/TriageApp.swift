import SwiftData
import SwiftUI

@main
struct TriageApp: App {
    @State private var zustand = AppZustand()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Einsatz.self, Gruppe.self, Patient.self)
        } catch {
            // Datenbank kaputt/inkompatibel (z. B. nach Schemaänderung während der Entwicklung):
            // lieber im Speicher weiterlaufen als abstürzen. App neu installieren löscht die alte Datenbank.
            print("ModelContainer fehlgeschlagen, nutze In-Memory-Speicher: \(error)")
            let konfig = ModelConfiguration(isStoredInMemoryOnly: true)
            container = try! ModelContainer(for: Einsatz.self, Gruppe.self, Patient.self, configurations: konfig)
        }
    }

    var body: some Scene {
        WindowGroup {
            StartView()
                .environment(zustand)
        }
        .modelContainer(container)
    }
}
