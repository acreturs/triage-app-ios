import Foundation
import SwiftData

/// VERTRAG für Datenhaltung (SwiftData, offline). UI liest/schreibt nur diese Typen.
@Model final class Einsatz {
    var id: UUID = UUID()
    var regelwerkID: String          // Dateiname in Rules/ ohne .json, z. B. "mstart"
    var lage: String                 // Lagebeschreibung = Hintergrundwissen, jederzeit änderbar
    var erstellt: Date = Date()
    @Relationship(deleteRule: .cascade) var patienten: [Patient] = []
    @Relationship(deleteRule: .cascade) var gruppen: [Gruppe] = []
    init(regelwerkID: String, lage: String) { self.regelwerkID = regelwerkID; self.lage = lage }
}

@Model final class Gruppe {
    var id: UUID = UUID()
    var name: String                 // z. B. "Ablage Nord", "RTW 3"
    var erstellt: Date = Date()
    init(name: String) { self.name = name }
}

@Model final class Patient {
    var id: UUID = UUID()
    var nummer: Int
    var kategorie: String?           // rot | gelb | gruen | schwarz – nil = noch nicht sicher
    var vorlaeufig: String = "rot"
    var manuellGesetzt: Bool = false // Kategorie vom Menschen überschrieben
    var standJSON: Data = Data("{}".utf8)     // TriageCore.Stand (Werte, Zitate, zuletzt gefragt)
    var verlaufJSON: Data = Data("[]".utf8)   // [TriageCore.Gespraechsschritt]
    var sprache: String?             // erkannte Sprache, z. B. "de", "en"
    var notiz: String = ""
    @Attribute(.externalStorage) var foto: Data?
    var gruppe: Gruppe?
    var erstellt: Date = Date()
    var geaendert: Date = Date()
    init(nummer: Int) { self.nummer = nummer }
}
